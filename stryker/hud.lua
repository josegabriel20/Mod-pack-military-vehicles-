-- stryker/hud.lua
-- Role-specific HUDs (Driver, RWS Gunner, Passenger) and Control Panels for Stryker 8x8 IFV

local S = core.get_translator("stryker")
local F = core.formspec_escape

stryker.hud_handles = stryker.hud_handles or {}
stryker.hud_roles = stryker.hud_roles or {}
stryker.hud_crosshair_y = stryker.hud_crosshair_y or {}

local function make_bar(pct)
	local filled = math.max(0, math.min(10, math.floor(pct / 10 + 0.5)))
	return "[" .. string.rep("#", filled) .. string.rep("-", 10 - filled) .. "]"
end

function stryker.remove_hud(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = stryker.hud_handles[pname]
	if handles then
		for _, id in pairs(handles) do
			if type(id) == "number" then
				player:hud_remove(id)
			end
		end
		stryker.hud_handles[pname] = nil
	end
	stryker.hud_roles[pname] = nil
	stryker.hud_crosshair_y[pname] = nil
end

function stryker.update_hud(veh, player)
	if not veh or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local role, p_idx = stryker.get_actor_role(veh, player)
	if not role then
		return
	end

	local handles = stryker.hud_handles[pname]
	if handles and stryker.hud_roles[pname] ~= role then
		stryker.remove_hud(player)
		handles = nil
	end

	local is_driver = (role == "driver")
	local is_gunner = (role == "gunner")
	local is_passenger = (role == "passenger")
	local chase_on = (is_driver and veh.driver_chase_cam)
		or (is_gunner and veh.gunner_chase_cam)
		or is_passenger
	local scope_active = is_gunner and (veh.gunner_scope_active == true) or false
	local cam_txt = chase_on and S("CAMERA: 3P Chase") or (is_gunner and S("CAMERA: 1P RWS Optic") or S("CAMERA: 1P Visor"))

	local seat_label
	if is_driver then
		seat_label = S("SEAT: DRIVER (Armored)") .. "   |   " .. cam_txt
	elseif is_gunner then
		seat_label = S("SEAT: GUNNER - RWS TURRET (Armored)") .. "   |   " .. cam_txt
	else
		seat_label = S("SEAT: PASSENGER #@1 (Armored)", p_idx or 1) .. "   |   " .. cam_txt
	end

	if not handles then
		handles = {}
		stryker.hud_roles[pname] = role

		-- Armored interior visor (only in 1P non-scoped view)
		handles.visor = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = 0.5},
			scale = {x = -100, y = -100},
			text = ((not chase_on and not scope_active) and "stryker_visor_overlay.png" or "stryker_blank.png"),
			z_index = -10,
		})

		-- Top Armor & Seat status
		handles.top_status = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.04},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0xA8F0A0,
		})

		-- Bottom controls hint
		handles.controls_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.84},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0xD2D6C8,
		})

		-- Menu badge
		handles.menu_btn_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.80, y = 0.78},
			scale = {x = 1.3, y = 1.3},
			text = "stryker_hud_menu_btn.png",
		})
		handles.menu_btn_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.84, y = 0.78},
			alignment = {x = 1, y = 0},
			text = is_gunner and S("[5 / E] MENU") or (is_passenger and S("[1 / E] MENU") or S("[2 / E] MENU")),
			number = 0x9BFF8C,
		})

		if is_driver then
			-- Driver HUD: Fuel gauge ONLY (NO weapon/ammo/crosshair)
			handles.fuel_icon = player:hud_add({
				hud_elem_type = "image",
				position = {x = 0.16, y = 0.78},
				scale = {x = 1.4, y = 1.4},
				text = "stryker_hud_fuel.png",
			})
			handles.fuel_text = player:hud_add({
				hud_elem_type = "text",
				position = {x = 0.19, y = 0.78},
				alignment = {x = 1, y = 0},
				text = "",
				number = 0xF5B942,
			})
		elseif is_gunner then
			-- Gunner HUD: Scope, Crosshair, Aim marker, Bullets, 40mm Grenades, Weapon readout (NO Fuel)
			handles.scope = player:hud_add({
				hud_elem_type = "image",
				position = {x = 0.5, y = 0.5},
				scale = {x = -100, y = -100},
				text = scope_active and "stryker_scope_overlay.png" or "stryker_blank.png",
				z_index = -5,
			})
			local init_3p = stryker.is_3p_aim(veh, player)
			local init_y = stryker.get_reticle_y(veh, player)
			handles.crosshair = player:hud_add({
				hud_elem_type = "image",
				position = {x = 0.5, y = init_y},
				alignment = {x = 0, y = 0},
				offset = {x = 0, y = 0},
				scale = init_3p and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5},
				text = init_3p and "stryker_crosshair_3p.png" or (scope_active and "stryker_blank.png" or "stryker_hud_crosshair.png"),
				z_index = 0,
			})
			handles.aim_marker = player:hud_add({
				hud_elem_type = "image_waypoint",
				world_pos = {x = 0, y = 0, z = 0},
				scale = {x = 1.15, y = 1.15},
				alignment = {x = 0, y = 0},
				offset = {x = 0, y = 0},
				text = "stryker_blank.png",
				z_index = 1,
			})
			handles.aim_range = player:hud_add({
				hud_elem_type = "text",
				position = {x = 0.5, y = init_y + 0.055},
				alignment = {x = 0, y = 0},
				offset = {x = 0, y = 0},
				text = "",
				number = 0xA8FF60,
				z_index = 2,
			})
			stryker.hud_crosshair_y[pname] = init_y

			handles.bullets_icon = player:hud_add({
				hud_elem_type = "image",
				position = {x = 0.22, y = 0.78},
				scale = {x = 1.4, y = 1.4},
				text = "stryker_hud_bullets.png",
			})
			handles.bullets_text = player:hud_add({
				hud_elem_type = "text",
				position = {x = 0.25, y = 0.78},
				alignment = {x = 1, y = 0},
				text = "",
				number = 0xE6D88A,
			})
			handles.grenades_icon = player:hud_add({
				hud_elem_type = "image",
				position = {x = 0.49, y = 0.78},
				scale = {x = 1.4, y = 1.4},
				text = "stryker_hud_grenades.png",
			})
			handles.grenades_text = player:hud_add({
				hud_elem_type = "text",
				position = {x = 0.52, y = 0.78},
				alignment = {x = 1, y = 0},
				text = "",
				number = 0xFF7B47,
			})
			handles.weapon_text = player:hud_add({
				hud_elem_type = "text",
				position = {x = 0.5, y = 0.73},
				alignment = {x = 0, y = 0},
				text = "",
				number = 0x9BFF8C,
			})
		end

		stryker.hud_handles[pname] = handles
	end

	-- Update Visor
	player:hud_change(handles.visor, "text",
		(not chase_on and not scope_active) and "stryker_visor_overlay.png" or "stryker_blank.png")

	-- Top Status (Armor + Flooded alert or Seat)
	local top_txt = S("ARMOR: @1/@2", math.floor(veh.hp), stryker.MAX_HP) .. "   |   " .. seat_label
	local top_col = is_gunner and 0xB8E986 or 0xA8F0A0
	if veh.flooded then
		top_txt = S("ARMOR: @1/@2", math.floor(veh.hp), stryker.MAX_HP) .. "   |   " .. S("ENGINE: OFF (Flooded in Water!)")
		top_col = 0xFF453A
	end
	player:hud_change(handles.top_status, "text", top_txt)
	player:hud_change(handles.top_status, "number", top_col)

	-- Controls Hint
	local controls_hint
	if is_driver then
		controls_hint = S("Hotbar [1]Camera [2]Menu | [E]Menu | [Shift]Exit")
	elseif is_gunner then
		controls_hint = S("Hotbar [1]Fire [2]Scope [3]Weapon [4]Camera [5]Menu | [Shift]Exit")
	else
		controls_hint = S("Hotbar [1]Menu [2]Exit | [E]Menu | [Shift]Exit")
	end
	player:hud_change(handles.controls_text, "text", controls_hint)

	if is_driver and handles.fuel_text then
		local fuel_pct = math.max(0, math.min(100, math.floor((veh.fuel / stryker.MAX_FUEL) * 100 + 0.5)))
		player:hud_change(handles.fuel_text, "text", S("FUEL: @1%", fuel_pct) .. " " .. make_bar(fuel_pct))
		player:hud_change(handles.fuel_text, "number", fuel_pct > 20 and 0xF5B942 or 0xFF453A)
	elseif is_gunner then
		local is_3p = stryker.is_3p_aim(veh, player)
		local target_y = stryker.get_reticle_y(veh, player)
		local target_tex = is_3p and "stryker_crosshair_3p.png" or (scope_active and "stryker_blank.png" or "stryker_hud_crosshair.png")
		local target_scale = is_3p and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5}

		player:hud_change(handles.scope, "text", scope_active and "stryker_scope_overlay.png" or "stryker_blank.png")
		if stryker.hud_crosshair_y[pname] ~= target_y then
			if handles.crosshair then player:hud_remove(handles.crosshair) end
			if handles.aim_range then player:hud_remove(handles.aim_range) end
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
			stryker.hud_crosshair_y[pname] = target_y
		else
			player:hud_change(handles.crosshair, "text", target_tex)
			player:hud_change(handles.crosshair, "scale", target_scale)
		end

		if not is_3p then
			player:hud_change(handles.aim_marker, "text", "stryker_blank.png")
			player:hud_change(handles.aim_range, "text", "")
		else
			stryker.update_3p_aim_hud(veh, player)
		end

		local weapon_label = (veh.gunner_weapon == "gl")
			and S("WEAPON: 40mm GRENADE LAUNCHER")
			or S("WEAPON: .50 CAL RWS MG")
		local gl_mode_label = (stryker.get_gl_mode(veh) == "smoke")
			and S("40mm TYPE: SMOKE")
			or S("40mm TYPE: HEDP")
		local scope_label = scope_active and S("SCOPE: ON (Zoom)") or S("SCOPE: OFF")
		player:hud_change(handles.weapon_text, "text", weapon_label .. "   |   " .. gl_mode_label .. "   |   " .. scope_label)
		player:hud_change(handles.bullets_text, "text", S("BULLETS: @1/@2", veh.bullets, stryker.MAX_BULLETS))
		player:hud_change(handles.grenades_text, "text", S("40mm: @1/@2", veh.grenades, stryker.MAX_GRENADES))
	end
end

function stryker.update_3p_aim_hud(veh, player)
	if not veh or not player or not player:is_player() then
		return
	end
	if stryker.get_actor_role(veh, player) ~= "gunner" then
		return
	end
	local pname = player:get_player_name()
	local handles = stryker.hud_handles[pname]
	if not handles or not handles.aim_marker or not handles.aim_range then
		return
	end
	if not stryker.is_3p_aim(veh, player) then
		player:hud_change(handles.aim_marker, "text", "stryker_blank.png")
		player:hud_change(handles.aim_range, "text", "")
		return
	end

	local aim = stryker.compute_3p_aim(veh, player)
	if not aim then
		return
	end

	if aim.blocked then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "stryker_aim_blocked.png")
		player:hud_change(handles.aim_range, "text", S("@1 m | BLOCKED", aim.dist))
		player:hud_change(handles.aim_range, "number", 0xFFA52D)
		return
	end

	if aim.hit_sky then
		player:hud_change(handles.aim_marker, "text", "stryker_blank.png")
	elseif aim.hit_entity then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "stryker_aim_enemy.png")
	else
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "stryker_aim_target.png")
	end

	local is_gl = (veh.gunner_weapon == "gl")
	local ammo = is_gl and veh.grenades or veh.bullets
	local cd = is_gl and (veh.gl_cd or 0) or (veh.mg_cd or 0)
	local dist_label = aim.hit_sky and "---" or tostring(aim.dist)

	if ammo <= 0 then
		player:hud_change(handles.aim_range, "text", S("@1 m | NO AMMO", dist_label))
		player:hud_change(handles.aim_range, "number", 0xFF5544)
	elseif is_gl and cd > 0.05 then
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

-- Strict Role-Based Touch Control & Resupply Panel
function stryker.show_control_panel(veh, player)
	if not veh or not player or not player:is_player() then
		return
	end

	local pname = player:get_player_name()
	local role, p_idx = stryker.get_actor_role(veh, player)
	if not role then
		return
	end

	local fuel_pct = math.max(0, math.min(100, math.floor((veh.fuel / stryker.MAX_FUEL) * 100 + 0.5)))

	local fs = {
		"formspec_version[6]",
	}

	if role == "driver" then
		local cam_btn = veh.driver_chase_cam and S("Camera: Far Chase (3P)") or S("Camera: Front Visor (1P)")
		table.insert(fs, "size[10.2,6.8]")
		table.insert(fs, "bgcolor[#161914EE;true]")
		table.insert(fs, "box[0,0;10.2,0.95;#35402AFF]")
		table.insert(fs, string.format("label[0.4,0.48;%s]", F(S("Stryker Driver Control Panel"))))
		table.insert(fs, "box[0.4,1.2;9.4,1.65;#22261FFF]")
		table.insert(fs, string.format("label[0.7,1.65;%s   |   %s]",
			F(S("ARMOR: @1/@2", math.floor(veh.hp), stryker.MAX_HP)),
			F(S("SEAT: DRIVER (Armored)"))))
		table.insert(fs, string.format("label[0.7,2.25;%s   |   %s]",
			F(S("FUEL: @1%", fuel_pct)),
			F(cam_btn)))
		table.insert(fs, string.format("button[0.4,3.15;4.5,0.9;btn_cam;%s]", F(cam_btn)))
		table.insert(fs, string.format("button[5.3,3.15;4.5,0.9;btn_refuel;%s]", F(S("Refuel Fuel (military_fuel)"))))
		table.insert(fs, string.format("button[0.4,4.35;4.5,0.9;btn_exit;%s]", F(S("Exit Vehicle (Sneak)"))))
		table.insert(fs, string.format("button[5.3,4.35;4.5,0.9;btn_close;%s]", F(S("Close Panel"))))
	elseif role == "gunner" then
		local scope_txt = veh.gunner_scope_active and S("Telescopic Sight: ON") or S("Telescopic Sight: OFF")
		local cam_btn = veh.gunner_chase_cam and S("Camera: Far Chase (3P)") or S("Camera: RWS Optic (1P)")
		local weapon_line = (veh.gunner_weapon == "gl")
			and S("WEAPON: 40mm GRENADE LAUNCHER")
			or S("WEAPON: .50 CAL RWS MG")
		local gl_btn_txt = (stryker.get_gl_mode(veh) == "smoke")
			and S("40mm Mode: Smoke")
			or S("40mm Mode: Explosive")

		table.insert(fs, "size[10.8,9.8]")
		table.insert(fs, "bgcolor[#161914EE;true]")
		table.insert(fs, "box[0,0;10.8,0.95;#35402AFF]")
		table.insert(fs, string.format("label[0.4,0.48;%s]", F(S("Stryker RWS Gunner Control Panel"))))
		table.insert(fs, "box[0.4,1.2;10.0,1.95;#22261FFF]")
		table.insert(fs, string.format("label[0.7,1.58;%s   |   %s]",
			F(S("ARMOR: @1/@2", math.floor(veh.hp), stryker.MAX_HP)),
			F(S("SEAT: GUNNER - RWS TURRET (Armored)"))))
		table.insert(fs, string.format("label[0.7,2.15;%s   |   %s]",
			F(S("BULLETS: @1/@2", veh.bullets, stryker.MAX_BULLETS)),
			F(S("40mm: @1/@2", veh.grenades, stryker.MAX_GRENADES))))
		table.insert(fs, string.format("label[0.7,2.70;%s   |   %s]", F(weapon_line), F(scope_txt)))

		table.insert(fs, string.format("button[0.4,3.45;4.8,0.9;btn_scope;%s]", F(S("Toggle Telescopic Sight"))))
		table.insert(fs, string.format("button[5.6,3.45;4.8,0.9;btn_weapon;%s]", F(S("Switch: .50 MG / 40mm GL"))))
		table.insert(fs, string.format("button[0.4,4.55;4.8,0.9;btn_gl_mode;%s]", F(gl_btn_txt)))
		table.insert(fs, string.format("button[5.6,4.55;4.8,0.9;btn_cam;%s]", F(cam_btn)))
		table.insert(fs, string.format("button[0.4,5.65;10.0,0.9;btn_exit;%s]", F(S("Exit Vehicle (Sneak)"))))

		-- Gunner Resupply: Ammo ONLY (NO Fuel button allowed!)
		table.insert(fs, "box[0.4,6.80;10.0,1.4;#242820FF]")
		table.insert(fs, string.format("button[0.65,7.10;4.6,0.85;btn_bullets;%s]", F(S("Reload .50 Bullets (+100)"))))
		table.insert(fs, string.format("button[5.55,7.10;4.6,0.85;btn_grenades;%s]", F(S("Load 40mm Grenades (+8)"))))
		table.insert(fs, string.format("button[3.2,8.45;4.4,0.85;btn_close;%s]", F(S("Close Panel"))))
	else
		-- Passenger Menu: 3P Chase Camera only & Exit ONLY
		table.insert(fs, "size[9.6,5.8]")
		table.insert(fs, "bgcolor[#161914EE;true]")
		table.insert(fs, "box[0,0;9.6,0.95;#35402AFF]")
		table.insert(fs, string.format("label[0.4,0.48;%s]", F(S("Stryker Passenger Panel"))))
		table.insert(fs, "box[0.4,1.2;8.8,1.35;#22261FFF]")
		table.insert(fs, string.format("label[0.7,1.62;%s   |   %s]",
			F(S("ARMOR: @1/@2", math.floor(veh.hp), stryker.MAX_HP)),
			F(S("SEAT: PASSENGER #@1 (Armored)", p_idx or 1))))
		table.insert(fs, string.format("label[0.7,2.15;%s]", F(S("CAMERA: 3P Chase"))))
		table.insert(fs, string.format("button[0.4,2.85;4.2,0.9;btn_exit;%s]", F(S("Exit Vehicle (Sneak)"))))
		table.insert(fs, string.format("button[5.0,2.85;4.2,0.9;btn_close;%s]", F(S("Close Panel"))))
	end

	core.show_formspec(pname, "stryker:panel", table.concat(fs, ""))
end
