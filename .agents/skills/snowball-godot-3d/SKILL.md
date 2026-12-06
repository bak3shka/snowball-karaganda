---
name: snowball-godot-3d
description: Model, shade, light, validate, and profile SnowBall assets and levels in Godot 4 Compatibility. Use for Blender to Godot work, materials, snow and ice effects, repeated geometry, district camera work, and WebGL performance.
---

# SnowBall 3D и Godot

## Визуальная работа

1. Проверь назначение ассета, силуэт и размер с игровой камеры. Сначала собери форму, затем цвет и материал. Проверь движение шара на максимальном наклоне и узкое окно.
2. Для моделей Blender используй редактируемый исходник и экспорт в glTF 2.0 / GLB. Проверь масштаб, ориентацию, нормали, материалы и положение опорной точки после импорта в Godot. У героя визуальная модель смотрит в сторону −Z, опорная точка у ног.
3. Используй общие меши и материалы для повторяющихся деталей. Когда замер показывает много вызовов отрисовки, проверь `MultiMeshInstance3D` для статических повторов с одинаковым материалом. Сохрани возможность редактирования исходной сцены.
4. Сравни изменения шейдеров снега, льда и стекла в Godot Compatibility. Сохрани читаемость ям, заморозки и потока снега. Проверяй прозрачность, тени и частицы по одному и при той же камере.
5. После изменения ассетов запусти smoke-тест. Если затронут снег, прогони тест симуляции и оба маршрута парка.

## Замер производительности

В корне проекта запусти с графическим дисплеем:

```sh
godot --path . --disable-vsync --script .agents/skills/snowball-godot-3d/scripts/profile_render.gd
```

Скрипт прогревает сцены и выводит медиану / p95 времени кадра, вызовы отрисовки и число примитивов. Сравни до и после на одном оборудовании и разрешении. Для цели хакатона измеряй WebGL на целевом ноутбуке. 30 FPS соответствуют примерно 33,3 мс на кадр. Облачный программный рендер пригоден для предварительного сравнения.

## Источники

- Порядок профилирования и поиска узких мест. [Game Developer](https://github.com/Jeffallan/claude-skills/tree/main/plugin/skills/game-developer)
- Инстансинг, разделение качества света и цены теней. [Three.js Agent Skills](https://github.com/emalorenzo/three-agent-skills)
- Силуэт, материалы, UV и проверки ассетов. [3D Modeling](https://github.com/majiayu000/claude-skill-registry-data/blob/a21980a5b576646393ed574f158d7dd92fae4c3f/data/3d-modeling/SKILL.md) · [Atlas 3D Design](https://github.com/MonumentalSystems/Atlas-Agent-Teams/tree/main/teams/3d-design)
- Шейдеры Godot и раздельные проверки стоимости эффектов. [Shader Techniques](https://github.com/majiayu000/claude-skill-registry-data/blob/a21980a5b576646393ed574f158d7dd92fae4c3f/data/shader-techniques/SKILL.md)
- Процедурные модели с bpy и запуск Blender из командной строки. [Blender Modeling](https://github.com/Andrew1326/dominations/tree/master/.claude/skills/blender-3d-modeling) · [Code Buddy Blender](https://github.com/phuetz/code-buddy/blob/7efa2bd0d805be075f125b97eca18cc5017e7cfc/.codebuddy/skills/bundled/blender/SKILL.md)

Первый замер и условия сравнения находятся в [отчёте](references/render-baseline.md).
