-- ztd05_vn16/hud.lua
-- Armored amphibious visor screen, bottom interactive reserves HUD, telescopic sight, and tactile control panel

local S = core.get_translator("ztd05_vn16")
local F = core.formspec_escape

ztd05_vn16.hud_handles = ztd05_vn16.hud_handles or {}
ztd05_vn16.hud_crosshair_y = ztd05_vn16.hud_crosshair_y or {}

local function make_bar(pct)
	local filled = math.max(0, math.min(10, math.floor(pct / 10 + 0.5)))
	return "[" .. string.rep("#", filled) .. string.rep("-", 10 - filled) .. "]"
end

local function get_target_reticle_y(tank)
	if ztd05_vn16.get_reticle_y then
		return ztd05_vn16.get_reticle_y(tank)
	end
	if not ztd05_vn16.is_3p_aim(tank) then
		return 0.5
	end
	return ztd05_vn16.RETICLE_Y_3P or 0.37
end

function ztd05_vn16.remove_hud(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = ztd05_vn16.hud_handles[pname]
	if handles then
		for _, id in pairs(handles) do
			player:hud_remove(id)
		end
		ztd05_vn16.hud_handles[pname] = nil
	end
	ztd05_vn16.hud_crosshair_y[pname] = nil
end

function ztd05_vn16.update_hud(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = ztd05_vn16.hud_handles[pname]

	local fuel_pct = math.max(0, math.min(100, math.floor((tank.fuel / ztd05_vn16.MAX_FUEL) * 100 + 0.5)))
	local weapon_label
	if tank.active_weapon == "cannon" then
		weapon_label = S("WEAPON: 105mm CANNON (HE)")
	else
		weapon_label = S("WEAPON: CANNON MG (Raycast)")
	end

	local scope_label = tank.scope_active and S("SCOPE: ON (Zoom)") or S("SCOPE: OFF")
	local mode_label = tank.in_water
		and S("HULL: AMPHIBIOUS (Floating)")
		or S("HULL: ARMORED (All-Terrain)")
	local controls_hint = S("Hotbar [1]Fire [2]Scope [3]Weapon [4]Camera [5]Menu | [Shift]Exit")

	if not handles then
		handles = {}
		handles.visor = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = 0.5},
			scale = {x = -100, y = -100},
			text = (not tank.chase_cam and not tank.scope_active) and "ztd05_visor_overlay.png" or "ztd05_blank.png",
			z_index = -10,
		})
		handles.scope = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = 0.5},
			scale = {x = -100, y = -100},
			text = tank.scope_active and "ztd05_scope_overlay.png" or "ztd05_blank.png",
			z_index = -5,
		})

		local init_is_3p = ztd05_vn16.is_3p_aim(tank)
		local init_y = get_target_reticle_y(tank)
		handles.crosshair = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.5, y = init_y},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			scale = init_is_3p and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5},
			text = init_is_3p and "ztd05_crosshair_3p.png" or (tank.scope_active and "ztd05_blank.png" or "ztd05_hud_crosshair.png"),
			z_index = 0,
		})
		handles.aim_marker = player:hud_add({
			hud_elem_type = "image_waypoint",
			world_pos = {x = 0, y = 0, z = 0},
			scale = {x = 1.15, y = 1.15},
			alignment = {x = 0, y = 0},
			offset = {x = 0, y = 0},
			text = "ztd05_blank.png",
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
		ztd05_vn16.hud_crosshair_y[pname] = init_y

		handles.fuel_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.14, y = 0.78},
			scale = {x = 1.4, y = 1.4},
			text = "ztd05_hud_fuel.png",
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
			text = "ztd05_hud_bullets.png",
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
			text = "ztd05_hud_shells.png",
		})
		handles.shells_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.60, y = 0.78},
			alignment = {x = 1, y = 0},
			text = "",
			number = 0xFF7B47,
		})

		handles.menu_btn_icon = player:hud_add({
			hud_elem_type = "image",
			position = {x = 0.80, y = 0.78},
			scale = {x = 1.3, y = 1.3},
			text = "ztd05_hud_menu_btn.png",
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
			number = 0xA8F0A0,
		})

		handles.controls_text = player:hud_add({
			hud_elem_type = "text",
			position = {x = 0.5, y = 0.83},
			alignment = {x = 0, y = 0},
			text = "",
			number = 0xD2D6C8,
		})

		ztd05_vn16.hud_handles[pname] = handles
	end

	local is_3p_aim = ztd05_vn16.is_3p_aim(tank)
	local target_y = get_target_reticle_y(tank)
	local target_tex = is_3p_aim and "ztd05_crosshair_3p.png" or (tank.scope_active and "ztd05_blank.png" or "ztd05_hud_crosshair.png")
	local target_scale = is_3p_aim and {x = 1.0, y = 1.0} or {x = 1.5, y = 1.5}

	player:hud_change(handles.visor, "text",
		(not tank.chase_cam and not tank.scope_active) and "ztd05_visor_overlay.png" or "ztd05_blank.png")
	player:hud_change(handles.scope, "text", tank.scope_active and "ztd05_scope_overlay.png" or "ztd05_blank.png")

	if ztd05_vn16.hud_crosshair_y[pname] ~= target_y then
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
		ztd05_vn16.hud_crosshair_y[pname] = target_y
	else
		player:hud_change(handles.crosshair, "text", target_tex)
		player:hud_change(handles.crosshair, "scale", target_scale)
	end

	if not is_3p_aim then
		player:hud_change(handles.aim_marker, "text", "ztd05_blank.png")
		player:hud_change(handles.aim_range, "text", "")
	end

	player:hud_change(handles.fuel_text, "text",
		S("FUEL: @1%", fuel_pct) .. " " .. make_bar(fuel_pct))
	player:hud_change(handles.fuel_text, "number", fuel_pct > 20 and 0xF5B942 or 0xFF453A)

	player:hud_change(handles.bullets_text, "text",
		S("BULLETS: @1/@2", tank.bullets, ztd05_vn16.MAX_BULLETS))
	player:hud_change(handles.shells_text, "text",
		S("SHELLS: @1/@2", tank.shells, ztd05_vn16.MAX_SHELLS))

	player:hud_change(handles.weapon_text, "text",
		weapon_label .. "   |   " .. scope_label)
	player:hud_change(handles.weapon_text, "number", 0x9BFF8C)

	player:hud_change(handles.top_status, "text",
		S("ARMOR: @1/@2", math.floor(tank.hp), ztd05_vn16.MAX_HP) .. "   |   " .. mode_label)
	player:hud_change(handles.top_status, "number", tank.in_water and 0x62E3FF or 0xA8F0A0)

	player:hud_change(handles.controls_text, "text", controls_hint)

	if is_3p_aim then
		ztd05_vn16.update_3p_aim_hud(tank, player)
	end
end

function ztd05_vn16.update_3p_aim_hud(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local handles = ztd05_vn16.hud_handles[pname]
	if not handles or not handles.aim_marker or not handles.aim_range then
		return
	end
	if not ztd05_vn16.is_3p_aim(tank) then
		player:hud_change(handles.aim_marker, "text", "ztd05_blank.png")
		player:hud_change(handles.aim_range, "text", "")
		return
	end

	local aim = ztd05_vn16.compute_3p_aim(tank, player)
	if not aim then
		return
	end

	if aim.blocked then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "ztd05_aim_blocked.png")
		player:hud_change(handles.aim_range, "text", S("@1 m | BLOCKED", aim.dist))
		player:hud_change(handles.aim_range, "number", 0xFFA52D)
		return
	end

	if aim.hit_sky then
		player:hud_change(handles.aim_marker, "text", "ztd05_blank.png")
	elseif aim.hit_entity then
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "ztd05_aim_enemy.png")
	else
		player:hud_change(handles.aim_marker, "world_pos", aim.marker_pos)
		player:hud_change(handles.aim_marker, "text", "ztd05_aim_target.png")
	end

	local is_cannon = (tank.active_weapon == "cannon")
	local ammo = is_cannon and tank.shells or tank.bullets
	local cd = is_cannon and (tank.cannon_cd or 0) or (tank.mg_cd or 0)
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
function ztd05_vn16.show_control_panel(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local fuel_pct = math.max(0, math.min(100, math.floor((tank.fuel / ztd05_vn16.MAX_FUEL) * 100 + 0.5)))
	local scope_txt = tank.scope_active and S("Telescopic Sight: ON") or S("Telescopic Sight: OFF")
	local weapon_line = (tank.active_weapon == "cannon")
		and S("WEAPON: 105mm CANNON (HE)")
		or S("WEAPON: CANNON MG (Raycast)")
	local mode_line = tank.in_water
		and S("HULL: AMPHIBIOUS (Floating)")
		or S("HULL: ARMORED (All-Terrain)")
	local cam_btn = tank.chase_cam and S("Camera: Far Chase (3P)") or S("Camera: Front Screen (1P)")

	local fs = {
		"formspec_version[6]",
		"size[10.8,8.85]",
		"bgcolor[#141A1CEE;true]",
		"box[0,0;10.8,0.95;#243B42FF]",
		string.format("label[0.4,0.48;%s]", F(S("ZTD-05 / VN16 Control & Resupply Panel"))),
		"box[0.4,1.2;10.0,2.1;#1D2528FF]",
		string.format("label[0.7,1.6;%s   |   %s]",
			F(S("ARMOR: @1/@2", math.floor(tank.hp), ztd05_vn16.MAX_HP)),
			F(mode_line)),
		string.format("label[0.7,2.15;%s   |   %s   |   %s]",
			F(S("FUEL: @1%", fuel_pct)),
			F(S("BULLETS: @1/@2", tank.bullets, ztd05_vn16.MAX_BULLETS)),
			F(S("SHELLS: @1/@2", tank.shells, ztd05_vn16.MAX_SHELLS))),
		string.format("label[0.7,2.75;%s   |   %s]", F(weapon_line), F(scope_txt)),

		-- Combat & Camera Buttons (No top turret on ZTD-05)
		string.format("button[0.4,3.6;4.8,0.9;btn_scope;%s]", F(S("Toggle Telescopic Sight"))),
		string.format("button[5.6,3.6;4.8,0.9;btn_cam;%s]", F(cam_btn)),
		string.format("button[0.4,4.75;4.8,0.9;btn_weapon;%s]", F(S("Switch: 105mm Cannon / Cannon MG"))),
		string.format("button[5.6,4.75;4.8,0.9;btn_exit;%s]", F(S("Exit Vehicle (Sneak)"))),

		-- Resupply Buttons (consumes craftable inventory items)
		"box[0.4,6.15;10.0,1.45;#1E2726FF]",
		string.format("button[0.6,6.45;3.05,0.85;btn_refuel;%s]", F(S("Refuel Gasoline (+50)"))),
		string.format("button[3.88,6.45;3.05,0.85;btn_bullets;%s]", F(S("Reload Bullets (+100)"))),
		string.format("button[7.15,6.45;3.05,0.85;btn_shells;%s]", F(S("Load 105mm Shells (+4)"))),

		string.format("button_exit[3.6,7.85;3.6,0.75;btn_close;%s]", F(S("Close Panel"))),
	}

	core.show_formspec(pname, "ztd05_vn16:panel", table.concat(fs))
end
