@warning_ignore_start("unused_signal")
extends Node
## Общие сигналы игры (autoload "Events"). Менять только втроём.
## Отправить: Events.play_pressed.emit()
## Слушать:   Events.play_pressed.connect(_on_play_pressed)

# --- Кнопки: посылает C (интерфейс). restart_pressed посылает ещё и B по клавише R ---
signal play_pressed
signal restart_pressed
signal next_pressed
signal menu_pressed
signal camera_toggled(enabled: bool)

# --- Управление: посылает B ---
## x: -1 влево .. 1 вправо; y: -1 от игрока .. 1 к игроку. Ноль: шар стоит ровно.
signal tilt_changed(tilt: Vector2)
signal shake_requested(power: float) # 0..1
## Точка экрана, где игрок хочет заморозить снег.
signal ice_requested(screen_pos: Vector2)
signal camera_status(status: String) # "off", "ok", "no_hands", "denied"

# --- Ход игры: посылает A (main) ---
signal menu_opened
signal district_travel_started(from: int, destination: int)
signal level_started(index: int) # с единицы
signal game_finished(total_time: float, total_gifts: int)

# --- События уровня: посылает B ---
signal level_won(time: float, gifts: int)
signal level_lost(reason: String) # "fall", "buried", "caught", "frozen"
signal warmth_changed(value: float) # 0..1
signal ice_changed(charges: int)
signal gift_collected(total: int)
signal king_buried(count: int) # сколько раз засыпало Мышиного короля, 1..3
signal postman_state_changed(state: String) # имя анимации
signal route_selected(route: StringName)
