(function () {
  "use strict";

  const VISION_BUNDLE_URL =
    "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.18/vision_bundle.mjs";
  const VISION_WASM_URL =
    "https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.18/wasm";
  const HAND_MODEL_URL =
    "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task";

  const DETECT_INTERVAL_MS = 55; // ~18 Hz inference to keep WebGL at 30+ FPS
  const GRACE_NO_HANDS_MS = 400;
  const DEADZONE = 0.09;
  const SMOOTH_TAU_S = 0.085;
  const MAX_TILT_ANGLE_RAD = 0.52;
  const NEUTRAL_Y = 0.52;
  const VERTICAL_RANGE = 0.22;
  const SINGLE_HAND_X_RANGE = 0.26;

  const SHAKE_SPEED_THRESHOLD = 1.25;
  const SHAKE_WINDOW_MS = 450;
  const SHAKE_COOLDOWN_MS = 850;

  const PINCH_ON_RATIO = 0.35;
  const PINCH_OFF_RATIO = 0.52;
  const PINCH_COOLDOWN_MS = 700;

  const state = {
    status: "off", // "off" | "ok" | "no_hands" | "denied"
    tiltX: 0,
    tiltY: 0,
    shakeSeq: 0,
    shakePower: 0,
    iceSeq: 0,
    iceX: 0.5,
    iceY: 0.5,
    hands: 0,
  };

  let enabled = false;
  let starting = false;
  let showPreview = true;
  let landmarker = null;
  let landmarkerPromise = null;
  let stream = null;
  let videoEl = null;
  let pipWrap = null;
  let pipCanvas = null;
  let pipBadge = null;
  let rafId = 0;

  let lastDetectAt = 0;
  let lastVideoTime = -1;
  let lastHandSeenAt = 0;
  let lastFrameAt = 0;

  let prevCenter = null;
  let prevCenterAt = 0;
  let peakVel = null;
  let maxShakeSpeed = 0;
  let reversals = [];
  let lastShakeAt = 0;

  let pinching = false;
  let lastPinchAt = 0;

  function clamp(v, lo, hi) {
    return v < lo ? lo : v > hi ? hi : v;
  }

  function applyDeadzone(v, dz) {
    const av = Math.abs(v);
    if (av <= dz) return 0;
    return Math.sign(v) * ((av - dz) / (1 - dz));
  }

  function ensureElements() {
    if (!videoEl) {
      videoEl = document.createElement("video");
      videoEl.autoplay = true;
      videoEl.muted = true;
      videoEl.playsInline = true;
      videoEl.style.display = "none";
      document.body.appendChild(videoEl);
    }

    if (!pipWrap) {
      pipWrap = document.createElement("div");
      pipWrap.id = "snowball-hands-pip";
      Object.assign(pipWrap.style, {
        position: "fixed",
        right: "14px",
        bottom: "14px",
        width: "168px",
        height: "126px",
        borderRadius: "12px",
        overflow: "hidden",
        border: "2px solid rgba(255,255,255,0.4)",
        background: "rgba(10, 18, 32, 0.75)",
        boxShadow: "0 8px 24px rgba(0,0,0,0.4)",
        zIndex: "9999",
        pointerEvents: "none",
        display: "none",
        fontFamily: "system-ui, -apple-system, sans-serif",
      });

      pipCanvas = document.createElement("canvas");
      pipCanvas.width = 168;
      pipCanvas.height = 126;
      Object.assign(pipCanvas.style, {
        width: "100%",
        height: "100%",
        display: "block",
      });

      pipBadge = document.createElement("div");
      Object.assign(pipBadge.style, {
        position: "absolute",
        left: "6px",
        top: "6px",
        padding: "2px 7px",
        borderRadius: "999px",
        fontSize: "10px",
        fontWeight: "600",
        color: "#fff",
        background: "rgba(0,0,0,0.6)",
      });

      pipWrap.appendChild(pipCanvas);
      pipWrap.appendChild(pipBadge);
      document.body.appendChild(pipWrap);
    }
  }

  let labels = { one: "", two: "", show: "", loading: "" };
  let requestVersion = 0;

  function setLabels(next) {
    labels = next;
    updatePipVisibility();
  }

  function updatePipVisibility() {
    if (!pipWrap) return;
    const visible = showPreview && enabled && stream !== null && state.status !== "denied";
    pipWrap.style.display = visible ? "block" : "none";
    if (!visible) return;
    if (state.status === "ok") {
      pipWrap.style.borderColor = "rgba(86, 227, 159, 0.85)";
      pipBadge.textContent = state.hands >= 2 ? labels.two : labels.one;
    } else {
      pipWrap.style.borderColor = "rgba(255, 196, 86, 0.8)";
      pipBadge.textContent = landmarker ? labels.show : labels.loading;
    }
  }

  function drawPreview(landmarksList, pinchPoint) {
    if (!pipCanvas || !pipWrap || pipWrap.style.display === "none") return;
    const ctx = pipCanvas.getContext("2d");
    const w = pipCanvas.width;
    const h = pipCanvas.height;
    ctx.clearRect(0, 0, w, h);

    if (videoEl && videoEl.readyState >= 2) {
      ctx.save();
      ctx.scale(-1, 1);
      ctx.drawImage(videoEl, -w, 0, w, h);
      ctx.restore();
    }

    if (landmarksList && landmarksList.length > 0) {
      ctx.fillStyle = "#56e39f";
      for (const lm of landmarksList) {
        for (let i = 0; i < lm.length; i++) {
          const x = (1 - lm[i].x) * w;
          const y = lm[i].y * h;
          ctx.beginPath();
          ctx.arc(x, y, i === 4 || i === 8 ? 3.2 : 1.8, 0, Math.PI * 2);
          ctx.fill();
        }
      }
    }

    if (pinchPoint) {
      ctx.strokeStyle = "#7dd3fc";
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.arc(pinchPoint.x * w, pinchPoint.y * h, 8, 0, Math.PI * 2);
      ctx.stroke();
    }
  }

  async function ensureLandmarker() {
    if (landmarker) return landmarker;
    if (landmarkerPromise) return landmarkerPromise;

    landmarkerPromise = (async () => {
      const visionMod = await import(VISION_BUNDLE_URL);
      const vision = await visionMod.FilesetResolver.forVisionTasks(VISION_WASM_URL);
      try {
        landmarker = await visionMod.HandLandmarker.createFromOptions(vision, {
          baseOptions: {
            modelAssetPath: HAND_MODEL_URL,
            delegate: "GPU",
          },
          runningMode: "VIDEO",
          numHands: 2,
          minHandDetectionConfidence: 0.5,
          minHandPresenceConfidence: 0.5,
          minTrackingConfidence: 0.5,
        });
      } catch (_gpuErr) {
        landmarker = await visionMod.HandLandmarker.createFromOptions(vision, {
          baseOptions: {
            modelAssetPath: HAND_MODEL_URL,
            delegate: "CPU",
          },
          runningMode: "VIDEO",
          numHands: 2,
          minHandDetectionConfidence: 0.5,
          minHandPresenceConfidence: 0.5,
          minTrackingConfidence: 0.5,
        });
      }
      return landmarker;
    })();

    try {
      return await landmarkerPromise;
    } catch (err) {
      landmarkerPromise = null;
      throw err;
    }
  }

  function analyzeHand(lm) {
    const palmIdx = [0, 5, 9, 13, 17];
    let sx = 0;
    let sy = 0;
    for (const idx of palmIdx) {
      sx += 1 - lm[idx].x;
      sy += lm[idx].y;
    }
    const mx = sx / palmIdx.length;
    const my = sy / palmIdx.length;
    const scale = Math.max(
      0.05,
      Math.hypot(lm[9].x - lm[0].x, lm[9].y - lm[0].y)
    );
    const thumb = lm[4];
    const index = lm[8];
    const pinchRatio =
      Math.hypot(thumb.x - index.x, thumb.y - index.y) / scale;
    const pinchX = clamp(1 - (thumb.x + index.x) * 0.5, 0, 1);
    const pinchY = clamp((thumb.y + index.y) * 0.5, 0, 1);
    return { mx, my, scale, pinchRatio, pinchX, pinchY };
  }

  function resetMotionState() {
    prevCenter = null;
    prevCenterAt = 0;
    peakVel = null;
    maxShakeSpeed = 0;
    reversals = [];
    pinching = false;
  }

  function processLandmarks(landmarksList, now) {
    const dt = lastFrameAt > 0 ? clamp((now - lastFrameAt) / 1000, 0.005, 0.25) : 0.05;
    lastFrameAt = now;

    if (!landmarksList || landmarksList.length === 0) {
      state.hands = 0;
      if (now - lastHandSeenAt > GRACE_NO_HANDS_MS) {
        state.status = "no_hands";
        resetMotionState();
      }
      const decay = 1 - Math.exp(-dt / SMOOTH_TAU_S);
      state.tiltX += (0 - state.tiltX) * decay;
      state.tiltY += (0 - state.tiltY) * decay;
      if (Math.abs(state.tiltX) < 0.002) state.tiltX = 0;
      if (Math.abs(state.tiltY) < 0.002) state.tiltY = 0;
      drawPreview(null, null);
      updatePipVisibility();
      return;
    }

    lastHandSeenAt = now;
    state.status = "ok";
    state.hands = landmarksList.length;

    const hands = landmarksList.map(analyzeHand).sort((a, b) => a.mx - b.mx);

    let rawX = 0;
    let rawY = 0;
    let centerX = 0;
    let centerY = 0;
    let avgScale = 0;

    if (hands.length >= 2) {
      const left = hands[0];
      const right = hands[hands.length - 1];
      const dx = Math.max(0.14, right.mx - left.mx);
      const dy = right.my - left.my;
      const angle = Math.atan2(dy, dx);
      rawX = clamp(angle / MAX_TILT_ANGLE_RAD, -1, 1);
      centerX = (left.mx + right.mx) * 0.5;
      centerY = (left.my + right.my) * 0.5;
      rawY = clamp((centerY - NEUTRAL_Y) / VERTICAL_RANGE, -1, 1);
      avgScale = (left.scale + right.scale) * 0.5;
    } else {
      const h = hands[0];
      rawX = clamp((h.mx - 0.5) / SINGLE_HAND_X_RANGE, -1, 1);
      rawY = clamp((h.my - NEUTRAL_Y) / VERTICAL_RANGE, -1, 1);
      centerX = h.mx;
      centerY = h.my;
      avgScale = h.scale;
    }

    const targetX = applyDeadzone(rawX, DEADZONE);
    const targetY = applyDeadzone(rawY, DEADZONE);
    const alpha = 1 - Math.exp(-dt / SMOOTH_TAU_S);
    state.tiltX = clamp(state.tiltX + (targetX - state.tiltX) * alpha, -1, 1);
    state.tiltY = clamp(state.tiltY + (targetY - state.tiltY) * alpha, -1, 1);

    // Shake detection: high speed + rapid direction reversals
    if (prevCenter !== null && prevCenterAt > 0) {
      const mdt = (now - prevCenterAt) / 1000;
      if (mdt > 0.01 && mdt < 0.25) {
        const scaleFactor = clamp(avgScale / 0.16, 0.7, 1.4);
        const vx = (centerX - prevCenter.x) / mdt / scaleFactor;
        const vy = (centerY - prevCenter.y) / mdt / scaleFactor;
        const speed = Math.hypot(vx, vy);

        if (speed >= SHAKE_SPEED_THRESHOLD) {
          maxShakeSpeed = Math.max(maxShakeSpeed, speed);
          if (peakVel === null) {
            peakVel = { x: vx, y: vy };
          } else if (vx * peakVel.x + vy * peakVel.y < 0) {
            reversals.push(now);
            peakVel = { x: vx, y: vy };
          }
        } else if (reversals.length > 0 && now - reversals[reversals.length - 1] > SHAKE_WINDOW_MS) {
          peakVel = null;
          maxShakeSpeed = 0;
        }

        reversals = reversals.filter((t) => now - t <= SHAKE_WINDOW_MS);
        if (reversals.length >= 2 && now - lastShakeAt >= SHAKE_COOLDOWN_MS) {
          state.shakeSeq += 1;
          state.shakePower = clamp(maxShakeSpeed / 3.0, 0.65, 1.0);
          lastShakeAt = now;
          reversals = [];
          peakVel = null;
          maxShakeSpeed = 0;
        }
      }
    }
    prevCenter = { x: centerX, y: centerY };
    prevCenterAt = now;

    // Pinch detection (smallest pinch ratio among visible hands)
    let bestPinch = hands[0];
    for (let i = 1; i < hands.length; i++) {
      if (hands[i].pinchRatio < bestPinch.pinchRatio) {
        bestPinch = hands[i];
      }
    }

    let pinchDot = null;
    if (!pinching && bestPinch.pinchRatio < PINCH_ON_RATIO) {
      if (now - lastPinchAt >= PINCH_COOLDOWN_MS) {
        state.iceSeq += 1;
        state.iceX = bestPinch.pinchX;
        state.iceY = bestPinch.pinchY;
        lastPinchAt = now;
        pinching = true;
      }
      pinchDot = { x: bestPinch.pinchX, y: bestPinch.pinchY };
    } else if (pinching) {
      if (bestPinch.pinchRatio > PINCH_OFF_RATIO) {
        pinching = false;
      } else {
        pinchDot = { x: bestPinch.pinchX, y: bestPinch.pinchY };
      }
    }

    drawPreview(landmarksList, pinchDot);
    updatePipVisibility();
  }

  function loop(now) {
    if (!enabled) return;
    rafId = requestAnimationFrame(loop);

    if (!videoEl || videoEl.readyState < 2) return;
    if (now - lastDetectAt < DETECT_INTERVAL_MS) return;
    if (videoEl.currentTime === lastVideoTime) return;

    lastDetectAt = now;
    lastVideoTime = videoEl.currentTime;

    if (!landmarker) {
      drawPreview(null, null);
      updatePipVisibility();
      return;
    }

    try {
      const result = landmarker.detectForVideo(videoEl, now);
      processLandmarks(result ? result.landmarks : null, now);
    } catch (_err) {
      // Ignore single-frame detection errors
    }
  }

  async function start() {
    if (enabled || starting) return state.status;
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      state.status = "denied";
      return state.status;
    }

    starting = true;
    const version = ++requestVersion;
    enabled = true;
    ensureElements();
    state.status = "no_hands";
    updatePipVisibility();

    try {
      const nextStream = await navigator.mediaDevices.getUserMedia({
        video: {
          width: { ideal: 320 },
          height: { ideal: 240 },
          frameRate: { ideal: 24, max: 30 },
          facingMode: "user",
        },
        audio: false,
      });

      if (version !== requestVersion) {
        nextStream.getTracks().forEach(track => track.stop());
        return state.status;
      }

      stream = nextStream;
      videoEl.srcObject = stream;
      await videoEl.play();
      updatePipVisibility();

      // Load MediaPipe after webcam is active so the user gets immediate feedback
      await ensureLandmarker();
      if (version !== requestVersion) {
        return state.status;
      }

      lastHandSeenAt = 0;
      lastFrameAt = performance.now();
      lastVideoTime = -1;
      rafId = requestAnimationFrame(loop);
    } catch (_err) {
      if (version !== requestVersion) return state.status;
      enabled = false;
      stopStream();
      state.status = "denied";
      updatePipVisibility();
    } finally {
      if (version === requestVersion) starting = false;
    }
    return state.status;
  }

  function stopStream() {
    if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
    if (stream) {
      for (const track of stream.getTracks()) {
        track.stop();
      }
      stream = null;
    }
    if (videoEl) {
      videoEl.srcObject = null;
    }
  }

  function stop() {
    requestVersion++;
    enabled = false;
    starting = false;
    stopStream();
    resetMotionState();
    state.status = "off";
    state.tiltX = 0;
    state.tiltY = 0;
    state.hands = 0;
    updatePipVisibility();
  }

  function setPreviewVisible(visible) {
    showPreview = Boolean(visible);
    updatePipVisibility();
  }

  function getStateJson() {
    return JSON.stringify(state);
  }

  window.SnowBallHands = {
    start,
    stop,
    getStateJson,
    setPreviewVisible,
    setLabels,
  };
})();
