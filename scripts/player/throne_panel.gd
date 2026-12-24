class_name ThronePanel
extends PanelContainer

## El panel de la derecha de la vista del trono (ThroneView), pensado colono a colono. Dos pestañas:
##
## - Colonos. Sin nadie elegido, la lista de los colonos de la base (qué hacen ahora, sus tareas y si les
##   falta algo); pinchando uno sale su ficha: lo que hace, su jornada (SettlerDuties) tarea a tarea con
##   dónde la hace, la parte de su tiempo que le dedica, ver la zona y quitarla; lo que le falta; «Añadir
##   tarea» (los oficios de SettlerOrders por categoría y, al elegir uno, dónde: una zona que ya hay de ese
##   oficio, alrededor de su casa o marcar una nueva en el mapa); y que te siga o dejarlo libre. Con
##   varios elegidos (Ctrl+clic), lo que se añade es para todos.
## - Zonas. Las zonas del trono (SettlerZones) de la base: cada una con quién trabaja en ella; la elegida,
##   con su nombre, cuántos caben y quitarla. «Nueva zona» marca una que llenan los que no tienen tareas.
##
## Va dentro de un ScrollContainer: nunca se corta. Se rehace solo cuando cambia lo que enseña
## (_signature); lo que cambia a cada rato (qué hace, las partes, cuántos trabajan) se pone al día con
## _live sin rehacerlo. Ver docs/villagers.md (El trono).

enum Tab {SETTLERS, ZONES}

const WIDTH := 520.0
const ICON := 34.0
const SMALL_ICON := 20.0
const ROW_H := 64.0
const NOW_COLOR := Color(1.0, 0.88, 0.35)

var view: ThroneView
var tab := Tab.SETTLERS
## La orden elegida en «Añadir tarea» a falta de decir dónde ({}: ninguna).
var pending := {}
## En la pestaña de zonas, eligiendo el oficio de una zona nueva.
var new_zone := false
## El colono de la fila bajo el ratón (para las líneas del mapa), o null.
var hovered: Companion

var _scale := 1.0
var _margin: MarginContainer
var _tabs: Array[Button] = []
var _scroll: ScrollContainer
var _page: VBoxContainer
var _hint: Label
var _keys: Label
var _zone_name: LineEdit
var _signature := ""
var _live: Array[Callable] = []


func _init() -> void:
	theme_type_variation = &"WindowPanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_margin = MarginContainer.new()
	add_child(_margin)
	var box := VBoxContainer.new()
	_margin.add_child(box)
	var title := Label.new()
	title.text = "THRONE_TITLE"
	title.theme_type_variation = &"HeaderLabel"
	box.add_child(title)
	var tabs := HBoxContainer.new()
	box.add_child(tabs)
	var group := ButtonGroup.new()
	for t in [Tab.SETTLERS, Tab.ZONES]:
		var button := Button.new()
		button.theme_type_variation = &"TabButton"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.button_pressed = t == tab
		button.pressed.connect(_on_tab.bind(t))
		tabs.add_child(button)
		_tabs.append(button)
	box.add_child(HSeparator.new())
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_scroll)
	_page = VBoxContainer.new()
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_page)
	box.add_child(HSeparator.new())
	_hint = Label.new()
	_hint.theme_type_variation = &"HintLabel"
	_hint.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_hint)
	_keys = Label.new()
	_keys.theme_type_variation = &"HintLabel"
	_keys.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_keys)


func set_ui_scale(s: float) -> void:
	_scale = s
	custom_minimum_size.x = WIDTH * s
	offset_left = -WIDTH * s
	for side in ["left", "top", "right", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, roundi(18.0 * s))
	_page.add_theme_constant_override("separation", roundi(8.0 * s))
	_signature = ""


func set_hint(text: String) -> void:
	_hint.text = text


func set_keys(text: String) -> void:
	_keys.text = text


## Escribiendo el nombre de una zona.
func typing() -> bool:
	return _zone_name != null and is_instance_valid(_zone_name) and _zone_name.has_focus()


func release_typing() -> void:
	if typing():
		_zone_name.release_focus()


## Vuelve a la lista (sin orden a medias).
func reset() -> void:
	pending = {}
	new_zone = false
	hovered = null
	_signature = ""


## Lo pone al día: lo rehace si ha cambiado lo que enseña y, siempre, lo que cambia a cada rato.
func refresh() -> void:
	if view == null:
		return
	var zones := view.base_zones()
	_tabs[0].text = tr("THRONE_TAB_SETTLERS") % view._settlers.size()
	_tabs[1].text = tr("THRONE_TAB_ZONES") % zones.size()
	_tabs[0].set_pressed_no_signal(tab == Tab.SETTLERS)
	_tabs[1].set_pressed_no_signal(tab == Tab.ZONES)
	var sig := _make_signature(zones)
	if sig != _signature:
		_signature = sig
		_rebuild(zones)
	for update in _live:
		update.call()


func _make_signature(zones: Array[Dictionary]) -> String:
	var parts: Array[String] = [str(tab), str(view._placing), str(view._placing_shift), str(view._zone_sel),
		str(pending.get("job", -1)), str(pending.get("shift", -1)), str(new_zone), str(view._settlers.size())]
	var picked := view.picked()
	for c in picked:
		parts.append(str(c.get_instance_id()))
		for duty in c.work.duties.list:
			parts.append("%d:%d:%d" % [int(duty.job), int(duty.shift), int(duty.zone_id)])
	if tab == Tab.SETTLERS and picked.is_empty():
		for c in view._settlers:
			parts.append("%d/%d/%d/%d" % [c.get_instance_id(), c.work.job, c.work.shift, c.work.duties.list.size()])
	if tab == Tab.ZONES or not pending.is_empty():
		for zone in zones:
			parts.append("z%d:%d:%d" % [int(zone.id), int(zone.job), int(zone.shift)])
	if tab == Tab.ZONES and view._zone_sel >= 0:
		for c in view.zone_members(view._zone_sel):
			parts.append("m%d" % c.get_instance_id())
	return "|".join(parts)


func _rebuild(zones: Array[Dictionary]) -> void:
	_live.clear()
	_zone_name = null
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	if tab == Tab.ZONES:
		_build_zones(zones)
		return
	var picked := view.picked()
	if picked.is_empty():
		_build_roster()
	elif picked.size() == 1:
		_build_sheet(picked[0], zones)
	else:
		_build_group(picked, zones)


# --- Colonos ----------------------------------------------------------------------------------------

## La lista de los colonos: una fila por colono, que lleva a su ficha.
func _build_roster() -> void:
	if view._settlers.is_empty():
		_page.add_child(_label("THRONE_EMPTY", &"HintLabel", true))
		return
	var top := HBoxContainer.new()
	_page.add_child(top)
	var all := _button("THRONE_PICK_ALL", view._select_all.bind(true))
	all.tooltip_text = tr("THRONE_PICK_ALL_TIP")
	top.add_child(all)
	for c in view._settlers:
		_page.add_child(_roster_row(c))


func _roster_row(c: Companion) -> Control:
	var row := _row_button()
	var box := row.get_child(0) as HBoxContainer
	var order := SettlerOrders.of(c)
	box.add_child(_icon(order.get("glyph", SettlerOrders.IDLE_GLYPH), order.get("color", SettlerOrders.IDLE_COLOR), ICON))
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_constant_override("separation", 0)
	box.add_child(text)
	text.add_child(_label(String(c.resident.get("name", "")), &""))
	var state := _label("", &"HintLabel")
	state.clip_text = true
	text.add_child(state)
	var glyphs := HBoxContainer.new()
	glyphs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyphs.add_theme_constant_override("separation", roundi(2.0 * _scale))
	box.add_child(glyphs)
	if c.work.duties.list.size() > 1:
		for duty in c.work.duties.list:
			var other := SettlerOrders.find(int(duty.job) as SettlerWork.Job, int(duty.shift))
			glyphs.add_child(_icon(other.get("glyph", SettlerOrders.IDLE_GLYPH),
				other.get("color", SettlerOrders.IDLE_COLOR), SMALL_ICON))
	var moon := _icon(&"rest", CompanionCards.REST_COLOR, SMALL_ICON)
	box.add_child(moon)
	var warn := _label("!", &"HeaderLabel")
	warn.add_theme_color_override("font_color", CompanionCards.WARN_COLOR)
	box.add_child(warn)
	_live.append(func() -> void:
		if not is_instance_valid(c):
			return
		state.text = view.status_of(c)
		moon.visible = c.work.resting()
		warn.visible = view.is_stuck(c) or c.meals.wanting() or c.warmth.cold)
	row.pressed.connect(func() -> void: _later(view.pick_from_panel.bind(c)))
	row.mouse_entered.connect(func() -> void: hovered = c)
	row.mouse_exited.connect(func() -> void:
		if hovered == c:
			hovered = null)
	return row


## La ficha de [c]: lo que hace, su jornada, añadir tareas y las órdenes de siempre.
func _build_sheet(c: Companion, zones: Array[Dictionary]) -> void:
	var top := HBoxContainer.new()
	_page.add_child(top)
	top.add_child(_button("THRONE_BACK", view._select_all.bind(false)))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	top.add_child(_button("THRONE_LOOK", view._look_at.bind(c)))
	_page.add_child(_label(String(c.resident.get("name", "")), &"HeaderLabel"))
	var state := _label("", &"")
	state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_page.add_child(state)
	_live.append(func() -> void:
		if not is_instance_valid(c):
			return
		state.text = view.status_of(c)
		var bad := view.is_stuck(c) or c.meals.wanting() or c.warmth.cold
		state.add_theme_color_override("font_color", CompanionCards.WARN_COLOR if bad
			else (CompanionCards.REST_COLOR if c.work.resting() else GameTheme.BONE)))

	var life := _label("", &"HintLabel", true)
	_page.add_child(life)
	_live.append(func() -> void:
		if is_instance_valid(c):
			life.text = view.life_of(c))

	_section("THRONE_WORKDAY")
	var duties := c.work.duties
	if duties.list.is_empty():
		_page.add_child(_label("THRONE_DUTY_NONE", &"HintLabel", true))
	else:
		_page.add_child(_label("THRONE_DUTY_HINT", &"HintLabel", true))
	for i in duties.list.size():
		_page.add_child(_duty_row(c, i))
	var wanting := _label("", &"", true)
	wanting.add_theme_color_override("font_color", CompanionCards.WARN_COLOR)
	_page.add_child(wanting)
	_live.append(func() -> void:
		if not is_instance_valid(c):
			return
		wanting.visible = not c.work.duties.wanting.is_empty()
		if wanting.visible:
			wanting.text = view.wanting_of(c))

	_section("THRONE_ADD_TASK")
	_build_add([c], zones)

	_section("THRONE_ORDERS")
	_build_orders()


## Una tarea de la jornada de [c]: su dibujo, el oficio y dónde, su parte del tiempo, verla y quitarla.
func _duty_row(c: Companion, i: int) -> Control:
	var duty := c.work.duties.list[i]
	var job := int(duty.job) as SettlerWork.Job
	var order := SettlerOrders.find(job, int(duty.shift))
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Inset"
	var box := HBoxContainer.new()
	panel.add_child(box)
	box.add_child(_icon(order.get("glyph", SettlerOrders.IDLE_GLYPH), order.get("color", SettlerOrders.IDLE_COLOR), ICON))
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 0)
	box.add_child(text)
	var name := _label("", &"")
	name.clip_text = true
	text.add_child(name)
	var where := _label("", &"HintLabel")
	where.clip_text = true
	text.add_child(where)
	var part := _label("", &"ValueLabel")
	part.tooltip_text = tr("THRONE_DUTY_SHARE_TIP")
	part.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(part)
	var look := _button("◎", view.look_at_duty.bind(c, i))
	look.tooltip_text = tr("THRONE_DUTY_LOOK")
	box.add_child(look)
	var remove := _button("✕", view._on_duty_remove.bind(c, i))
	remove.tooltip_text = tr("THRONE_DUTY_REMOVE")
	box.add_child(remove)
	_live.append(func() -> void:
		if not is_instance_valid(c) or i >= c.work.duties.list.size():
			return
		var now := i == c.work.duties.current
		name.text = ("▶ " if now else "") + tr(order.get("name", "SETTLER_JOB_NONE"))
		name.add_theme_color_override("font_color", NOW_COLOR if now else GameTheme.BONE)
		where.text = view.duty_place(c.work.duties.list[i])
		var shares := c.work.duties.shares()
		part.text = "%d %%" % roundi(shares[i] * 100.0) if i < shares.size() else "")
	return panel


## Varios elegidos: quiénes son (con quitarlos), añadir una tarea a todos y las órdenes de siempre.
func _build_group(picked: Array[Companion], zones: Array[Dictionary]) -> void:
	var top := HBoxContainer.new()
	_page.add_child(top)
	top.add_child(_button("THRONE_BACK", view._select_all.bind(false)))
	_page.add_child(_label(tr("THRONE_GROUP_TITLE") % picked.size(), &"HeaderLabel"))
	var flow := HFlowContainer.new()
	_page.add_child(flow)
	for c in picked:
		var chip := _button(String(c.resident.get("name", "")) + "  ✕", view.toggle_pick.bind(c))
		chip.tooltip_text = tr("THRONE_GROUP_DROP")
		flow.add_child(chip)
	_section("THRONE_ADD_TASK")
	_page.add_child(_label("THRONE_GROUP_ADD", &"HintLabel", true))
	_build_add(picked, zones)
	_section("THRONE_ORDERS")
	_build_orders()


## «Añadir tarea»: los oficios por categoría; elegido uno, dónde.
func _build_add(picked: Array[Companion], zones: Array[Dictionary]) -> void:
	if not pending.is_empty():
		_build_where(picked, zones)
		return
	_build_job_grid(_choose_task, false)


## Elegido el oficio de la tarea: sin zona (el cocinero, el herrero) se añade ya; si no, falta dónde.
func _choose_task(order: Dictionary) -> void:
	if order.zone == SettlerOrders.Zone.NONE:
		view.give_job(order, ThroneView.WHERE_NONE)
	else:
		pending = order


## Los oficios por categoría, dos por fila; [chosen] recibe la orden pinchada. Con [zoned], solo los que
## se hacen en una zona.
func _build_job_grid(chosen: Callable, zoned: bool) -> void:
	for category in SettlerOrders.CATEGORIES:
		var orders: Array[Dictionary] = []
		for order in SettlerOrders.in_category(category):
			if not zoned or order.zone != SettlerOrders.Zone.NONE:
				orders.append(order)
		if orders.is_empty():
			continue
		_page.add_child(_label(SettlerOrders.CATEGORY_NAMES[category], &"HintLabel", true))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", roundi(6.0 * _scale))
		grid.add_theme_constant_override("v_separation", roundi(6.0 * _scale))
		_page.add_child(grid)
		for order in orders:
			var button := _button(order.order, func() -> void: chosen.call(order))
			button.icon = GlyphTexture.new(order.glyph, ICON * _scale * 0.85, order.color)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.clip_text = true
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.tooltip_text = tr(order.order)
			grid.add_child(button)


## Dónde se hace la orden elegida: en una zona que ya hay de su oficio, alrededor de su casa o en una
## nueva que se marca en el mapa (mientras tanto, cómo marcarla).
func _build_where(picked: Array[Companion], zones: Array[Dictionary]) -> void:
	var head := HBoxContainer.new()
	_page.add_child(head)
	head.add_child(_icon(pending.glyph, pending.color, ICON))
	head.add_child(_label(tr("THRONE_WHERE") % tr(pending.order), &"SectionLabel"))
	if view._placing != SettlerWork.Job.NONE:
		_page.add_child(_label("THRONE_WHERE_MARKING", &"HintLabel", true))
		_page.add_child(_button("THRONE_CANCEL", view.cancel_placing))
		return
	var same := zones.filter(func(z: Dictionary) -> bool:
		return int(z.job) == int(pending.job) and (not SettlerOrders.uses_shift(pending.job) or int(z.shift) == int(pending.shift)))
	for zone: Dictionary in same:
		var id := int(zone.id)
		var row := _row_button()
		var box := row.get_child(0) as HBoxContainer
		box.add_child(_icon(pending.glyph, pending.color, SMALL_ICON))
		var text := _label("", &"")
		text.clip_text = true
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(text)
		var already := true
		for c in picked:
			already = already and c.work.duties.has_zone(id)
		row.disabled = already
		_live.append(func() -> void:
			var live := view.zone_by_id(id)
			if not live.is_empty():
				text.text = tr("THRONE_WHERE_ZONE") % [SettlerZones.title(live, self), view.zone_members(id).size(),
					view.zone_size(live)])
		row.pressed.connect(func() -> void: _later(view.give_job.bind(pending, id)))
		row.mouse_entered.connect(func() -> void: view.hover_zone = id)
		row.mouse_exited.connect(func() -> void:
			if view.hover_zone == id:
				view.hover_zone = -1)
		_page.add_child(row)
	if same.is_empty():
		_page.add_child(_label("THRONE_WHERE_NO_ZONE", &"HintLabel", true))
	if pending.zone == SettlerOrders.Zone.BASE:
		_page.add_child(_button("THRONE_WHERE_HOME", view.give_job.bind(pending, ThroneView.WHERE_HOME)))
	var mark := _button("THRONE_WHERE_NEW", view.start_placing.bind(pending, false))
	mark.theme_type_variation = &"AccentButton"
	_page.add_child(mark)
	_page.add_child(_button("THRONE_CANCEL", func() -> void: pending = {}))


func _build_orders() -> void:
	var flow := HFlowContainer.new()
	_page.add_child(flow)
	var follow := _button("THRONE_ORDER_FOLLOW", view._on_follow)
	follow.tooltip_text = tr("THRONE_ORDER_FOLLOW_TIP")
	flow.add_child(follow)
	var free := _button("THRONE_ORDER_FREE", view.clear_jobs)
	free.tooltip_text = tr("THRONE_ORDER_FREE_TIP")
	flow.add_child(free)


# --- Zonas ------------------------------------------------------------------------------------------

func _build_zones(zones: Array[Dictionary]) -> void:
	if new_zone:
		var head := HBoxContainer.new()
		_page.add_child(head)
		head.add_child(_label("THRONE_NEW_ZONE_PICK", &"SectionLabel", true))
		if view._placing != SettlerWork.Job.NONE:
			_page.add_child(_label("THRONE_WHERE_MARKING", &"HintLabel", true))
			_page.add_child(_button("THRONE_CANCEL", view.cancel_placing))
			return
		_page.add_child(_label("THRONE_NEW_ZONE_HINT", &"HintLabel", true))
		_build_job_grid(func(order: Dictionary) -> void: view.start_placing(order, true), true)
		_page.add_child(_button("THRONE_CANCEL", func() -> void: new_zone = false))
		return
	var add := _button("THRONE_NEW_ZONE", func() -> void: new_zone = true)
	add.theme_type_variation = &"AccentButton"
	_page.add_child(add)
	if zones.is_empty():
		_page.add_child(_label("THRONE_ZONES_NONE", &"HintLabel", true))
		return
	for zone in zones:
		_page.add_child(_zone_row(zone))
		if int(zone.id) == view._zone_sel:
			_page.add_child(_zone_detail(zone))


func _zone_row(zone: Dictionary) -> Control:
	var id := int(zone.id)
	var order := SettlerOrders.find(int(zone.job) as SettlerWork.Job, int(zone.shift))
	var row := _row_button()
	row.toggle_mode = true
	row.set_pressed_no_signal(id == view._zone_sel)
	var box := row.get_child(0) as HBoxContainer
	box.add_child(_icon(order.get("glyph", SettlerOrders.IDLE_GLYPH), order.get("color", SettlerOrders.IDLE_COLOR), ICON))
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_constant_override("separation", 0)
	box.add_child(text)
	var title := _label("", &"")
	title.clip_text = true
	text.add_child(title)
	var detail := _label("", &"HintLabel")
	detail.clip_text = true
	text.add_child(detail)
	_live.append(func() -> void:
		var live := view.zone_by_id(id)
		if live.is_empty():
			return
		title.text = SettlerZones.title(live, self)
		detail.text = tr("THRONE_ZONE_LINE") % [tr(order.get("name", "")), view.zone_members(id).size(),
			int(live.quota), view.zone_size(live)])
	row.pressed.connect(func() -> void: _later(view.select_zone.bind(id, true)))
	row.mouse_entered.connect(func() -> void: view.hover_zone = id)
	row.mouse_exited.connect(func() -> void:
		if view.hover_zone == id:
			view.hover_zone = -1)
	return row


## La zona elegida: su nombre, cuántos caben, quién trabaja en ella, verla y quitarla.
func _zone_detail(zone: Dictionary) -> Control:
	var id := int(zone.id)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Inset"
	var box := VBoxContainer.new()
	panel.add_child(box)
	_zone_name = LineEdit.new()
	_zone_name.max_length = 40
	_zone_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_zone_name.text = String(zone.get("name", ""))
	_zone_name.placeholder_text = tr(SettlerOrders.name_of(int(zone.job) as SettlerWork.Job, int(zone.shift)))
	_zone_name.tooltip_text = tr("THRONE_ZONE_NAME_TIP")
	_zone_name.text_changed.connect(view._on_zone_name)
	_zone_name.text_submitted.connect(func(_text: String) -> void: _zone_name.release_focus())
	box.add_child(_zone_name)
	var quota := HBoxContainer.new()
	box.add_child(quota)
	var label := _label("", &"")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quota.add_child(label)
	for pair in [["−", -1], ["+", 1]]:
		var button := _button(pair[0], view._on_zone_quota.bind(pair[1]))
		button.custom_minimum_size.x = 40.0 * _scale
		quota.add_child(button)
	_live.append(func() -> void:
		var live := view.zone_by_id(id)
		if not live.is_empty():
			label.text = tr("THRONE_ZONE_QUOTA") % int(live.quota))
	box.add_child(_label("THRONE_ZONE_WHO", &"HintLabel", true))
	var members := view.zone_members(id)
	if members.is_empty():
		box.add_child(_label("THRONE_ZONE_NOBODY", &"HintLabel", true))
	var flow := HFlowContainer.new()
	box.add_child(flow)
	for c in members:
		var who := _button(String(c.resident.get("name", "")), func() -> void:
			tab = Tab.SETTLERS
			view.pick_only(c))
		who.tooltip_text = tr("THRONE_ZONE_WHO_TIP")
		flow.add_child(who)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	actions.add_child(_button("THRONE_LOOK", view.look_at_zone.bind(id)))
	actions.add_child(_button("THRONE_ZONE_REMOVE", view._on_zone_remove))
	return panel


func _on_tab(t: Tab) -> void:
	if tab == t:
		return
	tab = t
	pending = {}
	new_zone = false
	if t == Tab.SETTLERS:
		view._zone_sel = -1
	view.cancel_placing()


# --- Piezas -----------------------------------------------------------------------------------------

## Hace [action] y pone al día la vista ya fuera de la señal del botón que la manda (rehacer el panel
## quita ese botón).
func _later(action: Callable) -> void:
	action.call_deferred()
	view._refresh.call_deferred()


func _button(text: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = tr(text)
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void: _later(pressed))
	return button


## Un botón del ancho del panel con un HBoxContainer dentro (que no coge el ratón) para su contenido.
func _row_button() -> Button:
	var row := Button.new()
	row.theme_type_variation = &"RecipeButton"
	row.focus_mode = Control.FOCUS_NONE
	row.custom_minimum_size.y = ROW_H * _scale
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad := 10.0 * _scale
	box.offset_left = pad
	box.offset_right = -pad
	box.offset_top = pad * 0.5
	box.offset_bottom = -pad * 0.5
	box.add_theme_constant_override("separation", roundi(10.0 * _scale))
	row.add_child(box)
	return row


func _label(text: String, variation: StringName, wrap := false) -> Label:
	var label := Label.new()
	label.text = tr(text)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _section(key: String) -> void:
	_page.add_child(HSeparator.new())
	_page.add_child(_label(key, &"SectionLabel"))


func _icon(glyph: StringName, color: Color, side: float) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = GlyphTexture.new(glyph, side * _scale, color)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.custom_minimum_size = Vector2.ONE * side * _scale
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon
