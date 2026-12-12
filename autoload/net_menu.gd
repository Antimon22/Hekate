class_name NetMenu
extends CanvasLayer
## Multiplayer menu (N): host, join by address, leave. Shows this PC's
## Tailscale IP to tell the other player, and a small status line in the
## top-right corner whenever you are online.

var _root: Control
var _ips: Label
var _address: LineEdit
var _name_edit: LineEdit
var _status: Label
var _hud: Label
var _leave: Button


func _ready() -> void:
	layer = 50
	_hud = Label.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_hud.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 6)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)

	# Full-screen catcher behind the panel: clicks outside it don't grab the mouse.
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(460, 0)
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Multiplayer"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	_ips = Label.new()
	_ips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_ips)

	var name_row := HBoxContainer.new()
	box.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "Your name"
	name_row.add_child(name_label)
	var name_edit := LineEdit.new()
	name_edit.text = Net.player_name
	name_edit.max_length = Net.NAME_MAX
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.focus_entered.connect(func() -> void: Net.typing = true)
	name_edit.focus_exited.connect(func() -> void:
		Net.typing = false
		Net.set_player_name(name_edit.text))
	name_edit.text_submitted.connect(func(t: String) -> void:
		Net.set_player_name(t)
		name_edit.release_focus())
	name_row.add_child(name_edit)
	_name_edit = name_edit

	var profile := Button.new()
	var label := func() -> String: return "Profil: %s  (P: wechseln)" % Profiles.profile().title
	profile.text = label.call()
	profile.pressed.connect(func() -> void: Profiles.cycle())
	Profiles.changed.connect(func(_p) -> void: profile.text = label.call())
	box.add_child(profile)

	var host := Button.new()
	host.text = "Host a game"
	host.pressed.connect(func() -> void: Net.host())
	box.add_child(host)

	box.add_child(HSeparator.new())
	var join_label := Label.new()
	join_label.text = "Join: the host's Tailscale IP or PC name"
	box.add_child(join_label)
	var row := HBoxContainer.new()
	box.add_child(row)
	_address = LineEdit.new()
	_address.placeholder_text = "100.x.y.z"
	_address.text = Net.last_address
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address.focus_entered.connect(func() -> void: Net.typing = true)
	_address.focus_exited.connect(func() -> void: Net.typing = false)
	_address.text_submitted.connect(func(t: String) -> void: Net.join(t))
	row.add_child(_address)
	var join := Button.new()
	join.text = "Join"
	join.pressed.connect(func() -> void: Net.join(_address.text))
	row.add_child(join)

	box.add_child(HSeparator.new())
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	_leave = Button.new()
	_leave.text = "Leave"
	_leave.pressed.connect(func() -> void: Net.leave())
	buttons.add_child(_leave)
	var close := Button.new()
	close.text = "Close (N)"
	close.pressed.connect(close_menu)
	buttons.add_child(close)

	Net.status_changed.connect(_on_status)
	_on_status(Net.status)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("net_menu"):
		if _root.visible:
			close_menu()
		else:
			open_menu()
		get_viewport().set_input_as_handled()
	elif _root.visible and event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()


func open_menu() -> void:
	var ips := Net.tailscale_ips()
	_ips.text = "Your Tailscale IP: %s" % ", ".join(ips) if not ips.is_empty() \
		else "Tailscale isn't connected on this PC (tray icon > Log in)."
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_menu() -> void:
	_address.release_focus()
	_name_edit.release_focus()
	Net.typing = false
	_root.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_status(text: String) -> void:
	_status.text = text
	_leave.disabled = text == "Offline"
	_hud.text = "" if text == "Offline" else text


## Status corner while online: the status plus one diagnosis line per
## other player (is their position arriving, same version, ...).
var _report_t := 0.0
func _process(delta: float) -> void:
	if not Net.is_online():
		return
	var report := Net.peer_report()
	_hud.text = Net.status if report.is_empty() else "%s\n%s" % [Net.status, report]
	_report_t += delta
	if _report_t > 5.0: # also into the log (Godot's Output panel)
		_report_t = 0.0
		print("[net] version %s | %s" % [Net.fingerprint(), report.replace("\n", " | ")])
