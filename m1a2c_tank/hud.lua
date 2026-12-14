-- m1a2c_tank/hud.lua
-- Armored visor screen, bottom interactive reserves HUD, telescopic sight, and tactile control panel

local S = core.get_translator("m1a2c_tank")
local F = core.formspec_escape

m1a2c_tank.hud_handles = m1a2c_tank.hud_handles or {}
m1a2c_tank.hud_crosshair_y = m1a2c_tank.hud_crosshair_y or {}

local function make_bar(pct)
	local filled = math.max(0, math.min(10, math.floor(pct / 10 + 0.5)))
	return "[" .. string.rep("#", filled) .. string.rep("-", 10 - filled) .. "]"
end

local function get_target_reticle_y(tank, player)
	if m1a2c_tank.get_reticle_y then
		return m1a2c_tank.get_reticle_y(tank, player)
	end
	if not m1a2c_tank.is_3p_aim(tank, player) then
		return 0.5
	end
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	if seat_mode == "top_mg" then
		return m1a2c_tank.RETICLE_Y_TOP_MG or 0.28
	end
	return m1a2c_tank.RETICLE_Y_3P or 0.37
end

function m1a2c_tank.remove_hud(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = m1a2c_tank.hud_handles[pname]
	if handles then
		for _, id in pairs(handles) do
			player:hud_remove(id)
		end
		m1a2c_tank.hud_handles[pname] = nil
	end
	m1a2c_tank.hud_crosshair_y[pname] = nil
end

function m1a2c_tank.update_hud(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = m1a2c_tank.hud_handles[pname]

	local fuel_pct = math.max(0, math.min(100, math.floor((tank.fuel / m1a2c_tank.MAX_FUEL) * 100 + 0.5)))
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	local is_inside = (seat_mode == "inside")
	local scope_active = is_inside and (tank.scope_active == true) or (not is_inside and tank.gunner_scope_active == true)
	local weapon_label
	if not is_inside then
		weapon_label = S("WEAPON: TOP .50 MG (EXPOSED!)")
	elseif tank.active_weapon == "cannon" then
		weapon_label = S("WEAPON: MAIN CANNON (120mm HE)")
	else
		weapon_label = S("WEAPON: COAXIAL MG (Raycast)")
	end

	local scope_label = scope_active and S("SCOPE: ON (Zoom)") or S("SCOPE: OFF")
	local seat_label = is_inside and S("SEAT: INSIDE (Armored / Immune)") or S("SEAT: TOP TURRET (Exposed!)")
	local controls_hint = is_inside
		and S("Hotbar [1]Fire [2]Scope [3]Weapon [4]Top MG [5]Menu | [Shift]Exit")
		or S("Hotbar [1]Fire [2]Scope [4]Go Inside [5]Menu | [Shift]Exit")

	if not handles then
		handles = {}
		-- Armored cockpit visor overlay (active in Front Screen 1P inside view; hidden on top MG or external Far Chase)
		handles.visor = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = 0.5},
			scale = {x = -100, y = -100},
			text = (is_inside and not tank.chase_cam and not scope_active) and "m1a2c_visor_overlay.png" or "m1a2c_blank.png",
			z_index = -10,
		})
		-- Telescopic sight overlay
		handles.scope = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = 0.5},
			scale = {x = -100, y = -100},
			text = scope_active and "m1a2c_scope_overlay.png" or "m1a2c_blank.png",
			z_index = -5,
		})
		-- Center aiming crosshair when scope is off (1st-person crosshair remains unchanged)
		local init_is_3p = m1a2c_tank.is_3p_aim(tank, player)
		local init_y = get_target_reticle_y(tank, player)
		handles.crosshair = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = init_y},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			scale = init_is_3p and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5},
			text = init_is_3p and "m1a2c_crosshair_3p.png" or (scope_active and "m1a2c_blank.png" or "m1a2c_hud_crosshair.png"),
			z_index = 0,
		})
		-- 3rd-person world-space barrel convergence / target lock indicator (hidden in 1st person)
		handles.aim_marker = player:hud_add({
			hud_elem_type = "image_waypoint",
			world_pos = {x = 0, y = 0, z = 0},
			scale = {x = 1.15, y = 1.15},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			text = "m1a2c_blank.png",
			z_index = 1,
		})
		-- Compact 3rd-person rangefinder & readiness readout below reticle (hidden in 1st person)
		handles.aim_range = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = init_y + 0.055},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			text = "",
			number = 0xA8FF60,
			z_index = 2,
		})
		m1a2c_tank.hud_crosshair_y[pname] = init_y

		-- Bottom Interactive Status Strip (positioned cleanly above clickable hotbar buttons)
		handles.fuel_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.14, y = 0.78},
			scale = {x = 1.4, y = 1.4},
			text = "m1a2c_hud_fuel.png",
		})
		handles.fuel_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.17, y = 0.78},
			alignment = {x = 1, y = 0},
			text = "",
			number = 0xF5B942,
		})

		handles.bullets_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.36, y = 0.78},
			scale = {x = 1.4, y = 1.4},
			text = "m1a2c_hud_bullets.png",
		})
		handles.bullets_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.39, y = 0.78},
			alignment = {x = 1, y = 0},
			text = "",
			number = 0xE6D88A,
		})

		handles.shells_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.57, y = 0.78},
			scale = {x = 1.4, y = 1.4},
			text = "m1a2c_hud_shells.png",
		})
		handles.shells_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.60, y = 0.78},
			alignment = {x = 1, y = 0},
			text = "",
			number = 0xFF7B47,
		})

		-- Dedicated Menu Button indicator on HUD
		handles.menu_btn_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.80, y = 0.78},
			scale = {x = 1.3, y = 1.3},
			text = "m1a2c_hud_menu_btn.png",
		})
		handles.menu_btn_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.84, y = 0.78},
			alignment = {x = 1, y = 0},
			text = S("[5 / E] MENU"),
			number = 0x9BFF8C,
		})

		handles.weapon_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.73},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0x9BFF8C,
		})

		handles.top_status = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.04},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0xE8D49A,
		})

		handles.controls_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.83},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0xD2D6C8,
		})

		m1a2c_tank.hud_handles[pname] = handles
	end

	local is_3p_aim = m1a2c_tank.is_3p_aim(tank, player)
	local target_y = get_target_reticle_y(tank, player)
	local target_tex = is_3p_aim and "m1a2c_crosshair_3p.png" or (scope_active and "m1a2c_blank.png" or "m1a2c_hud_crosshair.png")
	local target_scale = is_3p_aim and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5}

	player:hud_change(handles.visor, "text",
		(is_inside and not tank.chase_cam and not scope_active) and "m1a2c_visor_overlay.png" or "m1a2c_blank.png")
	player:hud_change(handles.scope, "text", scope_active and "m1a2c_scope_overlay.png" or "m1a2c_blank.png")

	if m1a2c_tank.hud_crosshair_y[pname] ~= target_y then
		if handles.crosshair then
			player:hud_remove(handles.crosshair)
		end
		if handles.aim_range then
			player:hud_remove(handles.aim_range)
		end
		handles.crosshair = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = target_y},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			scale = target_scale,
			text = target_tex,
			z_index = 0,
		})
		handles.aim_range = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = target_y + 0.055},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			text = "",
			number = 0xA8FF60,
			z_index = 2,
		})
		m1a2c_tank.hud_crosshair_y[pname] = target_y
	else
		player:hud_change(handles.crosshair, "text", target_tex)
		player:hud_change(handles.crosshair, "scale", target_scale)
	end

	if not is_3p_aim then
		player:hud_change(handles.aim_marker, "text", "m1a2c_blank.png")
		player:hud_change(handles.aim_range, "text", "")
	end

	player:hud_change(handles.fuel_text, "text",
		S("FUEL: @1%", fuel_pct) .. " " .. make_bar(fuel_pct))
	player:hud_change(handles.fuel_text, "number", fuel_pct > 20 and 0xF5B942 or 0xFF453A)

	player:hud_change(handles.bullets_text, "text",
		S("BULLETS: @1/@2", tank.bullets, m1a2c_tank.MAX_BULLETS))
	player:hud_change(handles.shells_text, "text",
		S("SHELLS: @1/@2", tank.shells, m1a2c_tank.MAX_SHELLS))

	player:hud_change(handles.weapon_text, "text",
		weapon_label .. "   |   " .. scope_label)
	player:hud_change(handles.weapon_text, "number", is_inside and 0x9BFF8C or 0xFF9F43)

	local top_txt = S("ARMOR: @1/@2", math.floor(tank.hp), m1a2c_tank.MAX_HP) .. "   |   " .. seat_label
	local top_col = is_inside and 0xA8F0A0 or 0xFF5544
	if tank.flooded then
		top_txt = S("ARMOR: @1/@2", math.floor(tank.hp), m1a2c_tank.MAX_HP) .. "   |   " .. S("ENGINE: OFF (Flooded in Water!)")
		top_col = 0xFF453A
	end
	player:hud_change(handles.top_status, "text", top_txt)
	player:hud_change(handles.top_status, "number", top_col)

	player:hud_change(handles.controls_text, "text", controls_hint)

	if is_3p_aim then
		m1a2c_tank.update_3p_aim_hud(tank, player)
	end
end

function m1a2c_tank.update_3p_aim_hud(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = m1a2c_tank.hud_handles[pname]
	if not handles or not handles.aim_marker or not handles.aim_range then
		return
	end
	if not m1a2c_tank.is_3p_aim(tank, player) then
		player:hud_change(handles.aim_marker, "text", "m1a2c_blank.png")
		player:hud_change(handles.aim_range, "text", "")
		return
	end

	local aim = m1a2c_tank.compute_3p_aim(tank, player)
	if not aim then
		return
	end

	if aim.blocked then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "m1a2c_aim_blocked.png")
		player:hud_change(handles.aim_range, "text", S("@1 m | BLOCKED", aim.dist))
		player:hud_change(handles.aim_range, "number", 0xFFA52D)
		return
	end

	if aim.hit_sky then
		player:hud_change(handles.aim_marker, "text", "m1a2c_blank.png")
	elseif aim.hit_entity then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "m1a2c_aim_enemy.png")
	else
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "m1a2c_aim_target.png")
	end

	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	local is_top = (seat_mode == "top_mg")
	local is_cannon = (not is_top and tank.active_weapon == "cannon")
	local ammo = is_cannon and tank.shells or tank.bullets
	local cd = is_cannon and (tank.cannon_cd or 0) or (is_top and (tank.top_mg_cd or 0) or (tank.mg_cd or 0))
	local dist_label = aim.hit_sky and "---" or tostring(aim.dist)

	if ammo <= 0 then
		player:hud_change(handles.aim_range, "text", S("@1 m | NO AMMO", dist_label))
		player:hud_change(handles.aim_range, "number", 0xFF5544)
	elseif is_cannon and cd > 0.05 then
		local cd_str = string.format("%.1f", cd)
		player:hud_change(handles.aim_range, "text", S("@1 m | RELOAD @2s", dist_label, cd_str))
		player:hud_change(handles.aim_range, "number", 0xFFD166)
	elseif aim.hit_entity then
		player:hud_change(handles.aim_range, "text", S("@1 m | TARGET", dist_label))
		player:hud_change(handles.aim_range, "number", 0xFF5A48)
	else
		player:hud_change(handles.aim_range, "text", S("@1 m | READY", dist_label))
		player:hud_change(handles.aim_range, "number", 0xA8FF60)
	end
end

-- Interactive Touch Control & Resupply Panel (Formspec)
function m1a2c_tank.show_control_panel(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local fuel_pct = math.max(0, math.min(100, math.floor((tank.fuel / m1a2c_tank.MAX_FUEL) * 100 + 0.5)))
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	local is_inside = (seat_mode == "inside")
	local scope_active = is_inside and (tank.scope_active == true) or (not is_inside and tank.gunner_scope_active == true)
	local scope_txt = scope_active and S("Telescopic Sight: ON") or S("Telescopic Sight: OFF")
	local seat_btn = is_inside and S("Climb to Top Machine Gun") or S("Return Inside Tank")

	local weapon_line
	if not is_inside then
		weapon_line = S("WEAPON: TOP .50 MG (EXPOSED!)")
	elseif tank.active_weapon == "cannon" then
		weapon_line = S("WEAPON: MAIN CANNON (120mm HE)")
	else
		weapon_line = S("WEAPON: COAXIAL MG (Raycast)")
	end

	local cam_btn = tank.chase_cam and S("Camera: Far Chase (3P)") or S("Camera: Front Screen (1P)")

	local fs = {
		"formspec_version[6]",
		"size[10.8,9.65]",
		"bgcolor[#161914EE;true]",
		"box[0,0;10.8,0.95;#3D3524FF]",
		string.format("label[0.4,0.48;%s]", F(S("M1A2C Tank Control & Resupply Panel"))),
		"box[0.4,1.2;10.0,2.1;#22261FFF]",
		string.format("label[0.7,1.6;%s   |   %s]",
			F(S("ARMOR: @1/@2", math.floor(tank.hp), m1a2c_tank.MAX_HP)),
			F(is_inside and S("SEAT: INSIDE (Armored / Immune)") or S("SEAT: TOP TURRET (Exposed!)"))),
		string.format("label[0.7,2.15;%s   |   %s   |   %s]",
			F(S("FUEL: @1%", fuel_pct)),
			F(S("BULLETS: @1/@2", tank.bullets, m1a2c_tank.MAX_BULLETS)),
			F(S("SHELLS: @1/@2", tank.shells, m1a2c_tank.MAX_SHELLS))),
		string.format("label[0.7,2.75;%s   |   %s]", F(weapon_line), F(scope_txt)),

		-- Combat & Position Buttons
		string.format("button[0.4,3.6;4.8,0.9;btn_scope;%s]", F(S("Toggle Telescopic Sight"))),
		string.format("button[5.6,3.6;4.8,0.9;btn_seat;%s]", F(seat_btn)),
	}

	if is_inside then
		table.insert(fs, string.format("button[0.4,4.75;4.8,0.9;btn_weapon;%s]", F(S("Switch: Cannon / Coaxial MG"))))
		table.insert(fs, string.format("button[0.4,5.85;4.8,0.9;btn_cam;%s]", F(cam_btn)))
	else
		table.insert(fs, "box[0.4,4.75;4.8,0.9;#2A2A27FF]")
		table.insert(fs, string.format("label[0.65,5.2;%s]", F(S("WEAPON: TOP .50 MG (EXPOSED!)"))))
	end

	table.insert(fs, string.format("button[5.6,4.75;4.8,0.9;btn_exit;%s]", F(S("Exit Tank (Sneak)"))))

	-- Resupply Buttons (consumes craftable inventory items)
	table.insert(fs, "box[0.4,7.0;10.0,1.45;#242820FF]")
	table.insert(fs, string.format("button[0.6,7.3;3.05,0.85;btn_refuel;%s]", F(S("Refuel Gasoline (+50)"))))
	table.insert(fs, string.format("button[3.88,7.3;3.05,0.85;btn_bullets;%s]", F(S("Reload Bullets (+100)"))))
	table.insert(fs, string.format("button[7.15,7.3;3.05,0.85;btn_shells;%s]", F(S("Load Tank Shells (+4)"))))

	table.insert(fs, string.format("button_exit[3.6,8.65;3.6,0.75;btn_close;%s]", F(S("Close Panel"))))

	core.show_formspec(pname, "m1a2c_tank:panel", table.concat(fs))
end
