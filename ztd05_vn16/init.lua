-- ztd05_vn16/init.lua
-- Main ZTD-05 / VN16 Amphibious Assault Tank: halfway floating buoyancy, full land speed on water,
-- no top turret, single shared main cannon for HE shells & MG bursts, foliage & selective snow clearing.

local S = core.get_translator("ztd05_vn16")
local modpath = core.get_modpath("ztd05_vn16")

ztd05_vn16 = ztd05_vn16 or {}
ztd05_vn16.MAX_HP = 550
ztd05_vn16.MAX_FUEL = 100
ztd05_vn16.MAX_BULLETS = 500
ztd05_vn16.MAX_SHELLS = 40
ztd05_vn16.RETICLE_Y_3P = 0.37
ztd05_vn16.CHASE_FOV_MULT = 1.18
ztd05_vn16.MAX_PASSENGERS = 3
ztd05_vn16.active_drivers = {}
ztd05_vn16.active_passengers = {}

dofile(modpath .. "/compat.lua")
dofile(modpath .. "/weapons.lua")
dofile(modpath .. "/hud.lua")
dofile(modpath .. "/crafts.lua")

local CONTROL_ITEMS = {
	"ztd05_vn16:btn_fire",
	"ztd05_vn16:btn_scope",
	"ztd05_vn16:btn_weapon",
	"ztd05_vn16:btn_cam",
	"ztd05_vn16:btn_menu",
}

local CHASE_BACK = 5.0
local CHASE_UP = 3.8
local CHASE_MIN_FRAC = 0.42
local CAM_1P_Z_DEFAULT = 6.60
local CAM_1P_Y_DEFAULT = 0.0
local CAM_1P_Y_SCOPE = 0.1
local HULL_HALF_W = 1.50
local HULL_BACK_Z = 2.10
local HULL_FRONT_3P = 2.35
local HULL_FRONT_1P = 7.05
local DEFAULT_CBOX = {-1.55, 0.0, -2.10, 1.55, 2.55, 2.35}
local FLOAT_SUBMERGE = 1.05

local function register_hud_button_item(name, desc, img, on_activate_fn)
	local function trigger(itemstack, user)
		if on_activate_fn and user and user:is_player() then
			on_activate_fn(user)
		end
		return itemstack
	end
	core.register_craftitem(name, {
		description = desc,
		inventory_image = img,
		wield_image = "ztd05_blank.png",
		wield_scale = {x = 0.001, y = 0.001, z = 0.001},
		stack_max = 1,
		range = 0,
		groups = {not_in_creative_inventory = 1},
		on_use = trigger,
		on_place = trigger,
		on_secondary_use = trigger,
		on_drop = function(itemstack)
			return itemstack
		end,
	})
end

register_hud_button_item("ztd05_vn16:btn_fire", S("Vehicle Fire Mode"), "ztd05_btn_fire.png")
register_hud_button_item("ztd05_vn16:btn_scope", S("Toggle Telescopic Sight"), "ztd05_btn_scope.png")
register_hud_button_item("ztd05_vn16:btn_weapon", S("Switch: 105mm Cannon / Cannon MG"), "ztd05_btn_weapon.png")
register_hud_button_item("ztd05_vn16:btn_cam", S("Toggle Camera (1P / 3P)"), "ztd05_btn_cam.png")
register_hud_button_item("ztd05_vn16:btn_menu", S("ZTD-05 Control & Resupply Menu"), "ztd05_btn_menu.png", function(player)
	local pname = player:get_player_name()
	local tank = ztd05_vn16.active_drivers[pname]
	if tank and (tank.menu_touch_cd or 0) <= 0 then
		tank.menu_touch_cd = 0.35
		ztd05_vn16.show_control_panel(tank, player)
	end
end)
register_hud_button_item("ztd05_vn16:slot_lock", "", "ztd05_blank.png")

local function equip_tank_hotbar(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local inv = player:get_inventory()
	local hotbar_cap = math.min(inv:get_size("main") or 8, 10)
	if meta:get_string("ztd05_saved_hotbar") == "" then
		local saved = {}
		for i = 1, hotbar_cap do
			saved[i] = inv:get_stack("main", i):to_string()
		end
		meta:set_string("ztd05_saved_hotbar", core.serialize(saved))
	end
	for i = 1, hotbar_cap do
		if i <= #CONTROL_ITEMS then
			inv:set_stack("main", i, ItemStack(CONTROL_ITEMS[i]))
		else
			inv:set_stack("main", i, ItemStack("ztd05_vn16:slot_lock"))
		end
	end
end

local function restore_tank_hotbar(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw = meta:get_string("ztd05_saved_hotbar")
	local inv = player:get_inventory()
	if raw ~= "" then
		local saved = core.deserialize(raw)
		if type(saved) == "table" then
			local hotbar_cap = math.min(inv:get_size("main") or 8, 10)
			for i = 1, hotbar_cap do
				local st = ItemStack(saved[i] or "")
				local sname = st:get_name()
				if sname:sub(1, 15) == "ztd05_vn16:btn_" or sname == "ztd05_vn16:slot_lock" then
					st = ItemStack("")
				end
				inv:set_stack("main", i, st)
			end
		end
		meta:set_string("ztd05_saved_hotbar", "")
	else
		local size = inv:get_size("main") or 32
		for i = 1, size do
			local st = inv:get_stack("main", i)
			if not st:is_empty() then
				local sname = st:get_name()
				if sname:sub(1, 15) == "ztd05_vn16:btn_" or sname == "ztd05_vn16:slot_lock" then
					inv:set_stack("main", i, ItemStack(""))
				end
			end
		end
	end
end

local function sanitize_visual_size(vs)
	if type(vs) ~= "table"
			or type(vs.x) ~= "number" or vs.x <= 0.05
			or type(vs.y) ~= "number" or vs.y <= 0.05 then
		return {x = 1, y = 1, z = 1}
	end
	return {x = vs.x, y = vs.y, z = (type(vs.z) == "number" and vs.z > 0.05) and vs.z or vs.x}
end

local function restore_player_visual_size(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw = meta:get_string("ztd05_orig_vsize")
	local vs = {x = 1, y = 1, z = 1}

	if raw ~= "" then
		local parsed = core.deserialize(raw)
		vs = sanitize_visual_size(parsed)
		meta:set_string("ztd05_orig_vsize", "")
	end
	player:set_properties({visual_size = vs})
end

local function get_chase_offsets_for_frac(frac)
	local f = frac or 1.0
	local back = CHASE_BACK * f
	local up = 3.0 + (CHASE_UP - 3.0) * f
	return back, up
end

local function get_chase_offsets(tank)
	return get_chase_offsets_for_frac(tank and tank.chase_frac)
end

local function compute_chase_target_frac(pos, look_yaw)
	local ray_origin = {x = pos.x, y = pos.y + 3.0, z = pos.z}
	local back_dir = core.yaw_to_dir(look_yaw + math.pi)
	local desired_rear = {
		x = pos.x + back_dir.x * CHASE_BACK,
		y = pos.y + 2.27 + CHASE_UP,
		z = pos.z + back_dir.z * CHASE_BACK,
	}
	local desired_len = vector.distance(ray_origin, desired_rear)
	if desired_len <= 0.1 then
		return 1.0
	end

	local ray = core.raycast(ray_origin, desired_rear, false, false)
	for pointed in ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local hit_pt = pointed.intersection_point or pointed.under
				local hit_dist = vector.distance(ray_origin, hit_pt)
				return math.max(CHASE_MIN_FRAC, math.min(1.0, (hit_dist - 0.95) / desired_len))
			end
		end
	end
	return 1.0
end

local function set_mcl_player_attached(player, state)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local att = state and true or nil
	if mcl_player then
		if mcl_player.player_attached then
			mcl_player.player_attached[pname] = att
		end
		if mcl_player.players and mcl_player.players[player] then
			mcl_player.players[player].attached = state and true or false
		end
	end
	if player_api and player_api.player_attached then
		player_api.player_attached[pname] = att
	end
	if sv_player and sv_player.player_attached then
		sv_player.player_attached[pname] = att
	end
	if state and mcl_sprint and mcl_sprint.players and mcl_sprint.players[pname] then
		if type(mcl_sprint.players[pname]) == "table" then
			mcl_sprint.players[pname].sprinting = false
		else
			mcl_sprint.players[pname] = false
		end
	end
end

local function enforce_mineclonia_camera_state(tank, player, is_passenger)
	if not tank or not player or not player:is_player() or not ztd05_vn16.is_mineclonia() then
		return
	end
	set_mcl_player_attached(player, true)

	local want_fov, want_mult
	if is_passenger then
		want_fov, want_mult = (ztd05_vn16.CHASE_FOV_MULT or 1.18), true
	elseif tank.scope_active then
		want_fov, want_mult = 0.32, true
	elseif tank.chase_cam then
		want_fov, want_mult = (ztd05_vn16.CHASE_FOV_MULT or 1.18), true
	else
		want_fov, want_mult = 0, false
	end

	if player.get_fov then
		local cur_fov, cur_mult = player:get_fov()
		if math.abs((cur_fov or 0) - want_fov) > 0.01 or (cur_mult == true) ~= want_mult then
			player:set_fov(want_fov, want_mult, 0)
		end
	else
		player:set_fov(want_fov, want_mult, 0)
	end

	if player.hud_get_flags then
		local flags = player:hud_get_flags()
		if flags and (flags.crosshair ~= false or flags.wielditem ~= false) then
			player:hud_set_flags({hotbar = true, wielditem = false, crosshair = false})
		end
	end
end

-- Exact world-space camera eye origin matching apply_seat_transform
function ztd05_vn16.get_camera_eye_pos(tank, driver)
	local tpos = tank.object:get_pos()
	local look_yaw = driver:get_look_horizontal() or tank.object:get_yaw() or 0
	local look_horiz = core.yaw_to_dir(look_yaw)
	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47

	if tank.chase_cam and not tank.scope_active then
		local back, up = get_chase_offsets(tank)
		return {
			x = tpos.x - look_horiz.x * back,
			y = tpos.y + 0.8 + eye_h + up,
			z = tpos.z - look_horiz.z * back,
		}
	end

	local oz = tank.cam_1p_z or CAM_1P_Z_DEFAULT
	local oy = tank.cam_1p_y or (tank.scope_active and CAM_1P_Y_SCOPE or CAM_1P_Y_DEFAULT)
	return {
		x = tpos.x + look_horiz.x * oz,
		y = tpos.y + 0.8 + eye_h + oy,
		z = tpos.z + look_horiz.z * oz,
	}
end

local function apply_fov(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	if tank.scope_active then
		player:set_fov(0.32, true, 0.12)
	elseif tank.chase_cam then
		player:set_fov(ztd05_vn16.CHASE_FOV_MULT, true, 0.15)
	else
		player:set_fov(0, false, 0.12)
	end
end

local function apply_seat_transform(tank, player, preserve_attach)
	if not tank or not player or not player:is_player() then
		return
	end
	if not preserve_attach and player:get_attach() then
		player:set_detach()
	end

	tank.cam_1p_z = nil
	tank.cam_1p_y = nil
	tank.last_1p_z = nil
	tank.last_1p_y = nil

	if not preserve_attach or player:get_attach() ~= tank.object then
		player:set_attach(tank.object, "", {x = 0, y = 8, z = 0}, {x = 0, y = 0, z = 0}, false)
	end

	if tank.chase_cam then
		if tank.scope_active then
			tank.cam_1p_z = CAM_1P_Z_DEFAULT
			tank.cam_1p_y = CAM_1P_Y_SCOPE
			tank.last_1p_z = CAM_1P_Z_DEFAULT
			tank.last_1p_y = CAM_1P_Y_SCOPE
			player:set_eye_offset({x = 0, y = CAM_1P_Y_SCOPE * 10, z = CAM_1P_Z_DEFAULT * 10}, {x = 0, y = 26, z = -140}, {x = 0, y = 26, z = 120})
		else
			local back, up = get_chase_offsets(tank)
			tank.last_cam_back = back
			player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
		end
	else
		tank.cam_1p_z = CAM_1P_Z_DEFAULT
		tank.cam_1p_y = CAM_1P_Y_DEFAULT
		tank.last_1p_z = CAM_1P_Z_DEFAULT
		tank.last_1p_y = CAM_1P_Y_DEFAULT
		player:set_eye_offset({x = 0, y = CAM_1P_Y_DEFAULT * 10, z = CAM_1P_Z_DEFAULT * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 100})
	end

	player:set_properties({visual_size = {x = 0, y = 0, z = 0}})
	player:hud_set_flags({
		hotbar = true,
		wielditem = false,
		crosshair = false,
	})
	set_mcl_player_attached(player, true)
end

local function apply_scope(tank, player, enabled)
	tank.scope_active = enabled
	tank.cam_1p_z = nil
	tank.cam_1p_y = nil
	tank.last_1p_z = nil
	tank.last_1p_y = nil
	if player and player:is_player() then
		apply_seat_transform(tank, player, true)
		apply_fov(tank, player)
	end
end

local function mount_driver(tank, player)
	local pname = player:get_player_name()
	if ztd05_vn16.active_drivers[pname] then
		return
	end

	tank.driver_name = pname
	tank.last_driver_name = pname
	tank.active_weapon = tank.active_weapon or "cannon"
	tank.scope_active = false
	tank.chase_cam = false
	tank.menu_touch_cd = 0
	tank.prev_ctrl = {aux1 = true, zoom = true, jump = true, LMB = true, RMB = true, sneak = true}
	tank.last_wield_idx = player:get_wield_index() or 1

	local tpos = tank.object and tank.object:get_pos()
	local tyaw = tank.object and tank.object:get_yaw() or 0
	tank.chase_frac = tpos and compute_chase_target_frac(tpos, tyaw) or 1.0
	tank.last_cam_back = nil

	local meta = player:get_meta()
	local existing = meta:get_string("ztd05_orig_vsize")
	local parsed_existing = (existing ~= "" and core.deserialize(existing)) or nil
	if not parsed_existing or (parsed_existing.x or 0) <= 0.05 or (parsed_existing.y or 0) <= 0.05 then
		local props = player:get_properties()
		local vs = sanitize_visual_size(props and props.visual_size)
		meta:set_string("ztd05_orig_vsize", core.serialize(vs))
	end

	ztd05_vn16.active_drivers[pname] = tank
	meta:set_string("ztd05_in_vehicle", "1")
	equip_tank_hotbar(player)
	apply_seat_transform(tank, player)
	apply_fov(tank, player)
	ztd05_vn16.update_hud(tank, player)
	ztd05_vn16.play_sound("ztd05_reload", tank.object:get_pos(), 0.7, 20)
end

local function restore_player_nametag(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw_nt = meta:get_string("ztd05_orig_nametag")
	if raw_nt ~= "" and player.set_nametag_attributes then
		local nt = core.deserialize(raw_nt)
		if type(nt) == "table" then
			player:set_nametag_attributes(nt)
		else
			player:set_nametag_attributes({text = player:get_player_name()})
		end
	end
	meta:set_string("ztd05_orig_nametag", "")
end

local function cleanup_player_view(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	ztd05_vn16.active_drivers[pname] = nil
	ztd05_vn16.active_passengers[pname] = nil
	if player:get_attach() then
		player:set_detach()
	end
	restore_player_visual_size(player)
	restore_player_nametag(player)
	player:set_eye_offset({x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0})
	player:set_fov(0, false, 0)
	player:hud_set_flags({
		wielditem = true,
		crosshair = true,
	})
	set_mcl_player_attached(player, false)
	if mcl_fovapi and type(mcl_fovapi.apply_fov_effects) == "function" then
		pcall(mcl_fovapi.apply_fov_effects, player)
	end
	restore_tank_hotbar(player)
	player:get_meta():set_string("ztd05_in_vehicle", "")
	ztd05_vn16.remove_hud(player)
	core.close_formspec(pname, "ztd05_vn16:panel")
end

local function is_passenger_in_tank(tank, pname)
	if not tank or not tank.passengers then
		return false
	end
	for i = 1, ztd05_vn16.MAX_PASSENGERS do
		if tank.passengers[i] == pname then
			return true, i
		end
	end
	return false
end

local function find_free_passenger_slot(tank)
	tank.passengers = tank.passengers or {}
	for i = 1, ztd05_vn16.MAX_PASSENGERS do
		if not tank.passengers[i] then
			return i
		end
	end
	return nil
end

local function count_passengers(tank)
	local n = 0
	if tank and tank.passengers then
		for i = 1, ztd05_vn16.MAX_PASSENGERS do
			if tank.passengers[i] then
				n = n + 1
			end
		end
	end
	return n
end

local function mount_passenger(tank, player, slot_idx)
	local pname = player:get_player_name()
	if ztd05_vn16.active_drivers[pname] or ztd05_vn16.active_passengers[pname] then
		return
	end

	tank.passengers = tank.passengers or {}
	tank.passenger_chase_frac = tank.passenger_chase_frac or {}
	tank.passenger_last_back = tank.passenger_last_back or {}
	tank.passenger_prev_ctrl = tank.passenger_prev_ctrl or {}

	local meta = player:get_meta()
	local existing = meta:get_string("ztd05_orig_vsize")
	local parsed_existing = (existing ~= "" and core.deserialize(existing)) or nil
	if not parsed_existing or (parsed_existing.x or 0) <= 0.05 or (parsed_existing.y or 0) <= 0.05 then
		local props = player:get_properties()
		local vs = sanitize_visual_size(props and props.visual_size)
		meta:set_string("ztd05_orig_vsize", core.serialize(vs))
	end
	if meta:get_string("ztd05_orig_nametag") == "" and player.get_nametag_attributes then
		local nt = player:get_nametag_attributes()
		if type(nt) == "table" then
			meta:set_string("ztd05_orig_nametag", core.serialize(nt))
		else
			meta:set_string("ztd05_orig_nametag", core.serialize({text = pname}))
		end
	end

	tank.passengers[slot_idx] = pname
	tank.passenger_prev_ctrl[pname] = {sneak = true}
	ztd05_vn16.active_passengers[pname] = tank
	meta:set_string("ztd05_in_vehicle", "1")

	if player:get_attach() then
		player:set_detach()
	end
	player:set_attach(tank.object, "", {x = 0, y = 8, z = 0}, {x = 0, y = 0, z = 0}, false)
	player:set_properties({visual_size = {x = 0, y = 0, z = 0}})
	if player.set_nametag_attributes then
		player:set_nametag_attributes({
			text = " ",
			color = {a = 0, r = 255, g = 255, b = 255},
			bgcolor = {a = 0, r = 0, g = 0, b = 0},
		})
	end
	player:hud_set_flags({
		hotbar = true,
		wielditem = false,
		crosshair = false,
	})
	set_mcl_player_attached(player, true)

	local tpos = tank.object and tank.object:get_pos()
	local look_yaw = player:get_look_horizontal() or (tank.object and tank.object:get_yaw()) or 0
	local pfrac = tpos and compute_chase_target_frac(tpos, look_yaw) or 1.0
	tank.passenger_chase_frac[pname] = pfrac
	tank.passenger_last_back[pname] = nil
	local back, up = get_chase_offsets_for_frac(pfrac)
	player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
	player:set_fov(ztd05_vn16.CHASE_FOV_MULT, true, 0.15)

	ztd05_vn16.play_sound("ztd05_reload", tank.object:get_pos(), 0.6, 20)
	core.chat_send_player(pname, S("Entered ZTD-05 / VN16 as passenger (@1/@2). Press Sneak to exit.",
		count_passengers(tank), ztd05_vn16.MAX_PASSENGERS))
end

local function eject_passenger(tank, pname, teleport_outside)
	if not tank or not pname or pname == "" then
		return
	end
	local slot_idx = nil
	if tank.passengers then
		for i = 1, ztd05_vn16.MAX_PASSENGERS do
			if tank.passengers[i] == pname then
				slot_idx = i
				tank.passengers[i] = nil
				break
			end
		end
	end
	if tank.passenger_chase_frac then tank.passenger_chase_frac[pname] = nil end
	if tank.passenger_last_back then tank.passenger_last_back[pname] = nil end
	if tank.passenger_prev_ctrl then tank.passenger_prev_ctrl[pname] = nil end
	ztd05_vn16.active_passengers[pname] = nil

	local p = core.get_player_by_name(pname)
	if p and p:is_player() then
		cleanup_player_view(p)
		if teleport_outside then
			local tpos = tank.object and tank.object:get_pos()
			if tpos then
				local yaw = tank.object:get_yaw() or 0
				local side_sign = (slot_idx == 2) and -1 or 1
				local back_shift = (slot_idx == 3) and -1.8 or 0
				local fwd = core.yaw_to_dir(yaw)
				local side_x = math.cos(yaw) * 3.0 * side_sign + fwd.x * back_shift
				local side_z = math.sin(yaw) * 3.0 * side_sign + fwd.z * back_shift
				local exit_y = tank.in_water and (tpos.y + 1.25) or (tpos.y + 0.6)
				p:set_pos({x = tpos.x + side_x, y = exit_y, z = tpos.z + side_z})
			end
		end
	end
end

local function eject_all_passengers(tank)
	if not tank or not tank.passengers then
		return
	end
	local to_eject = {}
	for i = 1, ztd05_vn16.MAX_PASSENGERS do
		if tank.passengers[i] then
			table.insert(to_eject, tank.passengers[i])
		end
	end
	for _, pname in ipairs(to_eject) do
		eject_passenger(tank, pname, true)
	end
end

function ztd05_vn16.eject_driver(tank, player)
	if not tank then
		return
	end
	local pname = tank.driver_name
	local drv = player or (pname and pname ~= "" and core.get_player_by_name(pname)) or nil

	if pname and pname ~= "" then
		ztd05_vn16.active_drivers[pname] = nil
	end
	tank.driver_name = ""
	tank.scope_active = false
	tank.cam_1p_z = nil
	tank.cam_1p_y = nil
	tank.last_1p_z = nil
	tank.last_1p_y = nil
	if tank.object then
		tank.last_cbox = nil
		tank.object:set_properties({collisionbox = DEFAULT_CBOX})
	end

	if drv and drv:is_player() then
		cleanup_player_view(drv)

		local tpos = tank.object and tank.object:get_pos()
		if tpos then
			local yaw = tank.object:get_yaw() or 0
			local side_x = math.cos(yaw) * 3.0
			local side_z = math.sin(yaw) * 3.0
			-- Eject slightly higher when floating on water so player exits onto the surface
			local exit_y = tank.in_water and (tpos.y + 1.25) or (tpos.y + 0.6)
			drv:set_pos({x = tpos.x + side_x, y = exit_y, z = tpos.z + side_z})
		end
	end
end

function ztd05_vn16.toggle_weapon(tank, player)
	if not tank or not player then
		return
	end
	tank.active_weapon = (tank.active_weapon == "cannon") and "coaxial" or "cannon"
	ztd05_vn16.play_sound("ztd05_click", tank.object:get_pos(), 0.8, 16)
	ztd05_vn16.update_hud(tank, player)
end

function ztd05_vn16.toggle_scope(tank, player)
	if not tank or not player then
		return
	end
	apply_scope(tank, player, not tank.scope_active)
	ztd05_vn16.play_sound("ztd05_click", tank.object:get_pos(), 0.8, 16)
	ztd05_vn16.update_hud(tank, player)
end

function ztd05_vn16.toggle_camera_mode(tank, player)
	if not tank or not player then
		return
	end
	tank.chase_cam = not tank.chase_cam
	if tank.chase_cam then
		local tpos = tank.object and tank.object:get_pos()
		local look_yaw = player:get_look_horizontal() or (tank.object and tank.object:get_yaw()) or 0
		tank.chase_frac = tpos and compute_chase_target_frac(tpos, look_yaw) or 1.0
		tank.last_cam_back = nil
	end
	apply_seat_transform(tank, player, true)
	apply_fov(tank, player)
	ztd05_vn16.play_sound("ztd05_click", tank.object:get_pos(), 0.8, 16)
	ztd05_vn16.update_hud(tank, player)
end

local function take_item_including_saved_hotbar(player, itemname)
	local inv = player:get_inventory()
	local stack = ItemStack(itemname .. " 1")
	if inv:contains_item("main", stack) then
		inv:remove_item("main", stack)
		return true
	end

	local meta = player:get_meta()
	local raw = meta:get_string("ztd05_saved_hotbar")
	if raw ~= "" then
		local saved = core.deserialize(raw)
		if type(saved) == "table" then
			local hotbar_cap = math.max(#saved, math.min(inv:get_size("main") or 8, 10))
			for i = 1, hotbar_cap do
				local slot_str = saved[i]
				if type(slot_str) == "string" and slot_str ~= "" then
					local st = ItemStack(slot_str)
					if st:get_name() == itemname and st:get_count() >= 1 then
						st:take_item(1)
						saved[i] = st:to_string()
						meta:set_string("ztd05_saved_hotbar", core.serialize(saved))
						return true
					end
				end
			end
		end
	end
	return false
end

local function try_refuel_from_inv(tank, player)
	if tank.fuel >= ztd05_vn16.MAX_FUEL then
		core.chat_send_player(player:get_player_name(), S("Fuel tank is already full."))
		return false
	end
	for itemname, val in pairs(military_fuel.registered_fuels) do
		if take_item_including_saved_hotbar(player, itemname) then
			tank.fuel = math.min(ztd05_vn16.MAX_FUEL, tank.fuel + val)
			ztd05_vn16.play_sound("ztd05_reload", tank.object:get_pos(), 0.8, 20)
			local pct = math.floor((tank.fuel / ztd05_vn16.MAX_FUEL) * 100 + 0.5)
			core.chat_send_player(player:get_player_name(), S("Vehicle refueled! Fuel: @1%", pct))
			return true
		end
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function try_rearm_bullets_from_inv(tank, player)
	if tank.bullets >= ztd05_vn16.MAX_BULLETS then
		core.chat_send_player(player:get_player_name(), S("Bullet magazine is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "ztd05_vn16:ammo_box") then
		tank.bullets = math.min(ztd05_vn16.MAX_BULLETS, tank.bullets + 100)
		ztd05_vn16.play_sound("ztd05_reload", tank.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(),
			S("Bullets reloaded! Bullets: @1/@2", tank.bullets, ztd05_vn16.MAX_BULLETS))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function try_rearm_shells_from_inv(tank, player)
	if tank.shells >= ztd05_vn16.MAX_SHELLS then
		core.chat_send_player(player:get_player_name(), S("Shell rack is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "ztd05_vn16:shell") then
		tank.shells = math.min(ztd05_vn16.MAX_SHELLS, tank.shells + 4)
		ztd05_vn16.play_sound("ztd05_reload", tank.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(),
			S("Shells loaded! Shells: @1/@2", tank.shells, ztd05_vn16.MAX_SHELLS))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function fire_active_weapon(self_tank, shooter)
	if self_tank.active_weapon == "cannon" then
		ztd05_vn16.fire_cannon(self_tank, shooter)
	else
		ztd05_vn16.fire_machine_gun(self_tank, shooter)
	end
end

local function is_water_node(nodename)
	if not nodename or nodename == "air" or nodename == "ignore" then
		return false
	end
	local def = core.registered_nodes[nodename]
	if not def then
		return false
	end
	if def.groups and (def.groups.water or 0) > 0 then
		return true
	end
	return def.liquidtype ~= "none" and nodename:find("water") ~= nil
end

-- Breaks ONLY leaves, foliage, flora, vines, lilypads, bushes, ferns (NEVER destroys wood trunks/logs!)
local function is_foliage_node(nodename)
	if not nodename or nodename == "air" or nodename == "ignore" then
		return false
	end
	local def = core.registered_nodes[nodename]
	if not def or not def.groups then
		return false
	end
	local g = def.groups
	if (g.tree or 0) > 0 or (g.log or 0) > 0 or (g.trunk or 0) > 0 or (g.wood or 0) > 0 then
		return false
	end
	if (g.soil or 0) > 0 or (g.dirt or 0) > 0 or (g.sand or 0) > 0
			or (g.stone or 0) > 0 or (g.water or 0) > 0 or (g.lava or 0) > 0 then
		return false
	end
	if (g.leaves or 0) > 0
			or (g.leafdecay or 0) > 0
			or (g.foliage or 0) > 0
			or (g.flora or 0) > 0
			or (g.vine or 0) > 0
			or (g.lilypad or 0) > 0
			or (g.sapling or 0) > 0
			or (g.fern or 0) > 0
			or (g.plant or 0) > 0
			or (g.bush or 0) > 0
			or (g.flower or 0) > 0 then
		return true
	end
	local lname = nodename:lower()
	if lname:find("leaves") or lname:find("foliage") or lname:find("vine") or lname:find("lilypad") then
		return true
	end
	return false
end

local function is_snow_node(nodename)
	if nodename == "default:snow" or nodename == "mcl_core:snow" then
		return true
	end
	if type(nodename) == "string" and nodename:sub(1, 13) == "mcl_core:snow_" then
		return tonumber(nodename:sub(14)) ~= nil
	end
	return false
end

local function is_1p_camera_mode(tank)
	return tank and ((not tank.chase_cam) or tank.scope_active == true)
end

local function is_solid_non_crushable(np, pname)
	local node = core.get_node_or_nil(np)
	local def = node and core.registered_nodes[node.name]
	if not def or not def.walkable then
		return false
	end
	if (is_foliage_node(node.name) or is_snow_node(node.name))
			and (pname == "" or not core.is_protected(np, pname)) then
		return false
	end
	return true
end

-- Computes water contact, surface height, and halfway-floating state (~1.05m submerged, stable when idle & driving)
local function get_water_state(pos, yaw, pname)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local base_y = math.floor(pos.y + 0.5)
	local samples = {
		{x = pos.x, z = pos.z},
		{x = pos.x + fwd.x * 1.4, z = pos.z + fwd.z * 1.4},
		{x = pos.x - fwd.x * 1.4, z = pos.z - fwd.z * 1.4},
		{x = pos.x + right.x * 1.0, z = pos.z + right.z * 1.0},
		{x = pos.x - right.x * 1.0, z = pos.z - right.z * 1.0},
	}

	local center_top_wy = nil
	local max_top_wy = nil
	local has_water = false

	for idx, s in ipairs(samples) do
		local nx = math.floor(s.x + 0.5)
		local nz = math.floor(s.z + 0.5)
		local col_top = nil
		for ny = base_y - 1, base_y + 2 do
			local node = core.get_node_or_nil({x = nx, y = ny, z = nz})
			if node and is_water_node(node.name) then
				col_top = ny
				for uy = ny + 1, ny + 4 do
					local unode = core.get_node_or_nil({x = nx, y = uy, z = nz})
					if unode and is_water_node(unode.name) then
						col_top = uy
					else
						break
					end
				end
				break
			end
		end
		if col_top then
			has_water = true
			if idx == 1 then
				center_top_wy = col_top
			end
			if not max_top_wy or col_top > max_top_wy then
				max_top_wy = col_top
			end
		end
	end

	local top_wy = center_top_wy or max_top_wy
	if not has_water or not top_wy then
		return {
			in_water = false,
			floating = false,
			water_surface_y = nil,
			target_float_y = nil,
		}
	end

	local water_surface_y = top_wy + 0.45
	local target_float_y = water_surface_y - FLOAT_SUBMERGE

	-- Find highest solid lakebed directly beneath the hull footprint
	local highest_bed_y = -1e9
	for _, ox in ipairs({0, -0.9, 0.9}) do
		for _, oz in ipairs({0, -0.9, 0.9}) do
			local bx = math.floor(pos.x + ox + 0.5)
			local bz = math.floor(pos.z + oz + 0.5)
			for dy = 0, -2, -1 do
				local np = {x = bx, y = base_y + dy, z = bz}
				if is_solid_non_crushable(np, pname or "") then
					local bed_top = np.y + 0.5
					if bed_top > highest_bed_y then
						highest_bed_y = bed_top
					end
					break
				end
			end
		end
	end

	-- Float whenever target halfway waterline sits above the lakebed (shallow 1-block shores stay on bottom to climb out)
	local floating = (target_float_y > highest_bed_y + 0.03) and (pos.y <= water_surface_y + 0.55)
	return {
		in_water = true,
		floating = floating,
		water_surface_y = water_surface_y,
		target_float_y = target_float_y,
	}
end

local function get_climbable_surface_y(cx, cz, y_min, y_max, pname)
	local cur = y_min
	for y = y_min + 1, y_max do
		if is_solid_non_crushable({x = cx, y = y, z = cz}, pname) then
			if (y - cur) <= 2 then
				cur = y
			else
				break
			end
		end
	end
	return cur
end

local function is_wall_over_two_blocks(nx, ny, nz, tank_ground_y, move_dir, pname)
	if ny < tank_ground_y + 3 then
		return false
	end

	local wall_top = ny
	for y = ny + 1, ny + 3 do
		if is_solid_non_crushable({x = nx, y = y, z = nz}, pname) then
			wall_top = y
		else
			break
		end
	end

	local sx = (move_dir.x > 0.25 and -1) or (move_dir.x < -0.25 and 1) or 0
	local sz = (move_dir.z > 0.25 and -1) or (move_dir.z < -0.25 and 1) or 0
	local front_cols = {}
	if sx ~= 0 then
		table.insert(front_cols, {x = nx + sx, z = nz})
	end
	if sz ~= 0 then
		table.insert(front_cols, {x = nx, z = nz + sz})
	end
	if sx ~= 0 and sz ~= 0 then
		table.insert(front_cols, {x = nx + sx, z = nz + sz})
	end

	local best_front = tank_ground_y
	for _, c in ipairs(front_cols) do
		local sy = get_climbable_surface_y(c.x, c.z, tank_ground_y, wall_top, pname)
		if sy > best_front then
			best_front = sy
		end
	end

	return (wall_top - best_front) >= 3
end

local function compute_oriented_aabb(fwd, right, w, back_len, front_len)
	local min_x, max_x = 1e9, -1e9
	local min_z, max_z = 1e9, -1e9
	for _, s in ipairs({-w, w}) do
		for _, f in ipairs({-back_len, front_len}) do
			local cx = right.x * s + fwd.x * f
			local cz = right.z * s + fwd.z * f
			if cx < min_x then min_x = cx end
			if cx > max_x then max_x = cx end
			if cz < min_z then min_z = cz end
			if cz > max_z then max_z = cz end
		end
	end
	return min_x, min_z, max_x, max_z
end

local function aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname)
	local min_nx = math.floor(pos.x + min_x + 0.08 + 0.5)
	local max_nx = math.floor(pos.x + max_x - 0.08 + 0.5)
	local min_nz = math.floor(pos.z + min_z + 0.08 + 0.5)
	local max_nz = math.floor(pos.z + max_z - 0.08 + 0.5)
	local min_ny = math.floor(pos.y + 2.25 + 0.5)
	local max_ny = math.floor(pos.y + 3.00 + 0.5)

	for nx = min_nx, max_nx do
		for nz = min_nz, max_nz do
			local dx = nx - pos.x
			local dz = nz - pos.z
			local lateral = math.abs(dx * right.x + dz * right.z)
			if lateral > HULL_HALF_W + 0.45 and (math.abs(dx) > 1.65 or math.abs(dz) > 1.65) then
				for ny = min_ny, max_ny do
					if is_solid_non_crushable({x = nx, y = ny, z = nz}, pname) then
						return true
					end
				end
			end
		end
	end
	return false
end

local function apply_tank_cbox(tank, cbox)
	local last = tank.last_cbox
	if last then
		local same = true
		for i = 1, 6 do
			if math.abs(last[i] - cbox[i]) >= 0.12 then
				same = false
				break
			end
		end
		if same then
			return
		end
	end
	local q = {}
	for i = 1, 6 do
		q[i] = math.floor(cbox[i] * 20 + 0.5) / 20
	end
	tank.last_cbox = q
	tank.object:set_properties({collisionbox = q})
end

local function update_tank_collisionbox(tank, pos, yaw, aim_yaw, driver)
	if not tank or not tank.object or not pos then
		return HULL_FRONT_3P
	end
	if not driver or not is_1p_camera_mode(tank) then
		apply_tank_cbox(tank, DEFAULT_CBOX)
		tank.safe_front_z = HULL_FRONT_3P
		return HULL_FRONT_3P
	end

	local orient_yaw = aim_yaw or yaw or 0
	local fwd = core.yaw_to_dir(orient_yaw)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local pname = tank.driver_name or ""
	local safe_f = HULL_FRONT_1P
	local tank_ground_y = math.floor(pos.y - 0.1 + 0.5)
	local fwd_voxel_half = 0.5 * (math.abs(fwd.x) + math.abs(fwd.z))

	for _, d in ipairs({1.4, 2.0, 2.6, 3.2, 3.8, 4.4, 5.0, 5.6, 6.2, 6.8, 7.2}) do
		if d > safe_f then
			break
		end
		local slope_hit = false
		for _, s in ipairs({-1.40, -0.70, 0, 0.70, 1.40}) do
			local sx = math.floor(pos.x + fwd.x * d + right.x * s + 0.5)
			local sz = math.floor(pos.z + fwd.z * d + right.z * s + 0.5)
			for dy = 3, 5 do
				local ny = tank_ground_y + dy
				if is_solid_non_crushable({x = sx, y = ny, z = sz}, pname)
						and not is_wall_over_two_blocks(sx, ny, sz, tank_ground_y, fwd, pname) then
					local face_dist = ((sx - pos.x) * fwd.x + (sz - pos.z) * fwd.z) - fwd_voxel_half
					safe_f = math.min(safe_f, math.max(1.85, face_dist - 0.15))
					slope_hit = true
					break
				end
			end
			if slope_hit then
				break
			end
		end
	end

	for _, s in ipairs({0, -0.70, 0.70, -1.35, 1.35}) do
		for _, ry in ipairs({pos.y + 2.35, pos.y + 2.95}) do
			local r_start = {x = pos.x + fwd.x * 1.1 + right.x * s, y = ry, z = pos.z + fwd.z * 1.1 + right.z * s}
			local r_end = {x = pos.x + fwd.x * (safe_f + 0.25) + right.x * s, y = ry, z = pos.z + fwd.z * (safe_f + 0.25) + right.z * s}
			local ray = core.raycast(r_start, r_end, false, false)
			for pointed in ray do
				if pointed.type == "node" then
					local np = pointed.under
					if is_solid_non_crushable(np, pname) then
						local hit_pt = pointed.intersection_point or np
						local hdist = 1.1 + vector.distance(r_start, hit_pt)
						if hdist < HULL_FRONT_1P - 0.60 then
							safe_f = math.min(safe_f, math.max(1.85, hdist - 0.12))
						end
						break
					end
				end
			end
		end
	end

	local candidate_f = safe_f
	local min_x, min_z, max_x, max_z = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, candidate_f)
	if candidate_f > 2.2 and aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
		for _, try_f in ipairs({5.8, 4.8, 3.8, 2.9, 2.35, 1.85}) do
			if try_f < candidate_f then
				local tx1, tz1, tx2, tz2 = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, try_f)
				candidate_f = try_f
				min_x, min_z, max_x, max_z = tx1, tz1, tx2, tz2
				if try_f <= 1.90 or not aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
					break
				end
			end
		end
	end

	apply_tank_cbox(tank, {min_x, 0.0, min_z, max_x, 2.85, max_z})
	tank.safe_front_z = candidate_f
	return candidate_f
end

local function update_1p_safe_camera(tank, pos, driver, aim_yaw, dtime, safe_front_z)
	if not tank or not driver then
		return
	end
	if tank.chase_cam and not tank.scope_active then
		return
	end

	local base_z = CAM_1P_Z_DEFAULT
	local base_y = tank.scope_active and CAM_1P_Y_SCOPE or CAM_1P_Y_DEFAULT
	local max_allowed_z = math.min(base_z, math.max(1.15, (safe_front_z or HULL_FRONT_1P) - 0.35))
	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local eye_base_y = pos.y + 0.8 + eye_h
	local origin_y = eye_base_y + base_y
	local look_horiz = core.yaw_to_dir(aim_yaw)
	local look_right = {x = look_horiz.z, y = 0, z = -look_horiz.x}
	local max_scan = max_allowed_z + 0.55
	local pname = tank.driver_name or ""

	local min_hit_dist = nil
	local side_offsets = {0, -0.55, 0.55}
	local vert_offsets = {0, -0.35, 0.35}
	for _, vo in ipairs(vert_offsets) do
		for _, s in ipairs(side_offsets) do
			local r_start = {
				x = pos.x + look_right.x * s,
				y = origin_y + vo,
				z = pos.z + look_right.z * s,
			}
			local r_end = {
				x = r_start.x + look_horiz.x * max_scan,
				y = origin_y + vo,
				z = r_start.z + look_horiz.z * max_scan,
			}
			local ray = core.raycast(r_start, r_end, false, false)
			for pointed in ray do
				if pointed.type == "node" then
					local np = pointed.under
					if is_solid_non_crushable(np, pname) then
						local hit_pt = pointed.intersection_point or np
						local hdist = vector.distance(r_start, hit_pt)
						if not min_hit_dist or hdist < min_hit_dist then
							min_hit_dist = hdist
						end
						break
					end
				end
			end
		end
	end

	local target_z = max_allowed_z
	if min_hit_dist and min_hit_dist < max_scan then
		target_z = math.max(1.15, math.min(max_allowed_z, min_hit_dist - 0.75))
	end

	local cur_z = tank.cam_1p_z or base_z
	if target_z < cur_z then
		cur_z = target_z
	else
		local blend = math.min(1, 10.0 * dtime)
		cur_z = cur_z + (target_z - cur_z) * blend
		if math.abs(base_z - cur_z) < 0.05 and max_allowed_z >= base_z - 0.05 then
			cur_z = base_z
		end
	end

	-- Elevate above the ~3.18m turret roof ONLY if tightly retracted behind barrel-clear zone
	local cur_y = base_y
	if cur_z < 5.75 then
		cur_y = 2.10
		local check_x = pos.x + look_horiz.x * cur_z
		local check_z = pos.z + look_horiz.z * cur_z
		for cy = 1, 2 do
			if is_solid_non_crushable({x = math.floor(check_x + 0.5), y = math.floor(eye_base_y + cur_y + 0.5) + cy - 1, z = math.floor(check_z + 0.5)}, pname) then
				cur_y = base_y
				break
			end
		end
	end

	tank.cam_1p_z = cur_z
	tank.cam_1p_y = cur_y

	if math.abs(cur_z - (tank.last_1p_z or base_z)) > 0.04 or math.abs(cur_y - (tank.last_1p_y or base_y)) > 0.04 then
		tank.last_1p_z = cur_z
		tank.last_1p_y = cur_y
		if tank.chase_cam and tank.scope_active then
			driver:set_eye_offset({x = 0, y = cur_y * 10, z = cur_z * 10}, {x = 0, y = 26, z = -140}, {x = 0, y = 26, z = 120})
		else
			driver:set_eye_offset({x = 0, y = cur_y * 10, z = cur_z * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 100})
		end
	end
end

local function is_1p_camera_blocked(tank, pos, driver, move_dir, step_dist)
	if not is_1p_camera_mode(tank) or not move_dir then
		return false
	end
	local cam_pos = ztd05_vn16.get_camera_eye_pos(tank, driver)
	if not cam_pos then
		return false
	end

	local pname = tank.driver_name or ""
	local forward_reach = 1.25 + step_dist
	local perp_limit = 1.15
	local perp_limit_sq = perp_limit * perp_limit
	local tank_ground_y = math.floor(pos.y - 0.1 + 0.5)

	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local base_eye_y = pos.y + 0.8 + eye_h + (tank.scope_active and 0.8 or 0.6)
	local min_ny = math.max(tank_ground_y + 2, math.floor(math.min(cam_pos.y, base_eye_y) - 0.50 + 0.5))
	local max_ny = math.floor(math.max(cam_pos.y, base_eye_y) + 0.45 + 0.5)
	if max_ny < min_ny then
		return false
	end

	local end_x = cam_pos.x + move_dir.x * forward_reach
	local end_z = cam_pos.z + move_dir.z * forward_reach
	local min_nx = math.floor(math.min(cam_pos.x, end_x) - perp_limit + 0.5)
	local max_nx = math.floor(math.max(cam_pos.x, end_x) + perp_limit + 0.5)
	local min_nz = math.floor(math.min(cam_pos.z, end_z) - perp_limit + 0.5)
	local max_nz = math.floor(math.max(cam_pos.z, end_z) + perp_limit + 0.5)

	for nx = min_nx, max_nx do
		for nz = min_nz, max_nz do
			local dx = nx - cam_pos.x
			local dz = nz - cam_pos.z
			local along = dx * move_dir.x + dz * move_dir.z
			if along >= -0.25 and along <= (forward_reach + 0.45) then
				local perp_sq = math.max(0, dx * dx + dz * dz - along * along)
				if perp_sq <= perp_limit_sq then
					for ny = min_ny, max_ny do
						if is_solid_non_crushable({x = nx, y = ny, z = nz}, pname)
								and is_wall_over_two_blocks(nx, ny, nz, tank_ground_y, move_dir, pname) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function is_3p_camera_obstructed(tank, pos, driver, chase_obstructed, moving, hor_speed)
	if chase_obstructed then
		return true
	end
	local cam_pos = ztd05_vn16.get_camera_eye_pos(tank, driver)
	if not cam_pos then
		return false
	end

	local min_cam_ny = math.max(math.floor(pos.y + 2.1 + 0.5), math.floor(cam_pos.y - 1.05 + 0.5))
	local max_cam_ny = math.floor(cam_pos.y + 0.95 + 0.5)
	if max_cam_ny >= min_cam_ny then
		local min_cx = math.floor(cam_pos.x - 1.15 + 0.5)
		local max_cx = math.floor(cam_pos.x + 1.15 + 0.5)
		local min_cz = math.floor(cam_pos.z - 1.15 + 0.5)
		local max_cz = math.floor(cam_pos.z + 1.15 + 0.5)
		for nx = min_cx, max_cx do
			for nz = min_cz, max_cz do
				for ny = min_cam_ny, max_cam_ny do
					local node = core.get_node_or_nil({x = nx, y = ny, z = nz})
					local def = node and core.registered_nodes[node.name]
					if def and (def.walkable or is_foliage_node(node.name)) then
						return true
					end
				end
			end
		end
	end

	local corridors = {
		{
			from = {x = pos.x, y = pos.y + 3.0, z = pos.z},
			to = cam_pos,
		},
		{
			from = {x = pos.x, y = pos.y + 2.4, z = pos.z},
			to = {x = cam_pos.x, y = math.max(pos.y + 2.3, cam_pos.y - 1.2), z = cam_pos.z},
		},
	}
	for _, seg in ipairs(corridors) do
		local dist = vector.distance(seg.from, seg.to)
		if dist > 0.4 then
			local cam_ray = core.raycast(seg.from, seg.to, false, false)
			for pointed in cam_ray do
				if pointed.type == "node" then
					local node = core.get_node_or_nil(pointed.under)
					local def = node and core.registered_nodes[node.name]
					if def and (def.walkable or is_foliage_node(node.name)) then
						local hit_pt = pointed.intersection_point or pointed.under
						if vector.distance(seg.from, hit_pt) < dist - 0.25 then
							return true
						end
						break
					end
				end
			end
		end
	end

	local min_hx = math.floor(pos.x - 2.4 + 0.5)
	local max_hx = math.floor(pos.x + 2.4 + 0.5)
	local min_hz = math.floor(pos.z - 2.4 + 0.5)
	local max_hz = math.floor(pos.z + 2.4 + 0.5)
	local min_hy = math.floor(pos.y + 2.2 + 0.5)
	local max_hy = math.floor(pos.y + 4.8 + 0.5)
	local hull_hits = 0
	for nx = min_hx, max_hx do
		for nz = min_hz, max_hz do
			for ny = min_hy, max_hy do
				local node = core.get_node_or_nil({x = nx, y = ny, z = nz})
				local def = node and core.registered_nodes[node.name]
				if def and (def.walkable or is_foliage_node(node.name)) then
					hull_hits = hull_hits + 1
					if hull_hits >= 4 or (moving and hor_speed < 1.8 and hull_hits >= 2) then
						return true
					end
				end
			end
		end
	end

	return false
end

local function has_foliage_under_vehicle(pos, yaw, pname, front_reach)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local max_f = math.max(3.6, front_reach or 3.6)
	for f = -3.0, max_f, 0.90 do
		for s = -2.2, 2.2, 0.90 do
			for _, dy in ipairs({-2, -1, 0}) do
				local np = {
					x = math.floor(pos.x + fwd.x * f + right.x * s + 0.5),
					y = math.floor(pos.y + 0.15 + dy + 0.5),
					z = math.floor(pos.z + fwd.z * f + right.z * s + 0.5),
				}
				local node = core.get_node_or_nil(np)
				if node and is_foliage_node(node.name) and (not pname or pname == "" or not core.is_protected(np, pname)) then
					return true
				end
			end
		end
	end
	return false
end

-- Breaks ONLY leaves, foliage & obstructing/canopy snow — NEVER breaks wood trunks or logs
local function crush_foliage_on_contact(tank, pos, yaw, move_dir, pname, front_reach, vy, on_foliage, snow_blocked)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local mlen = move_dir and math.sqrt(move_dir.x * move_dir.x + move_dir.z * move_dir.z) or 0
	local mdir = (mlen > 0.01) and {x = move_dir.x / mlen, y = 0, z = move_dir.z / mlen} or nil
	local mright = mdir and {x = mdir.z, y = 0, z = -mdir.x} or nil
	local default_front = 5.45
	local hull_under_max_f = math.max(3.8, front_reach or 3.8)
	local max_f = mdir and math.max(default_front, (front_reach or (tank and tank.safe_front_z) or HULL_FRONT_1P) + 1.25) or math.max(default_front, front_reach or default_front)
	local crushed = false
	local crushed_under = false
	local crushed_cols = {}
	local seen = {}

	local falling_or_on_foliage = (vy and math.abs(vy) > 1.0) or on_foliage or false
	local min_dy_under = falling_or_on_foliage and -6 or -2
	local max_dy = 4

	local function try_crush_node(wx, wy, wz, dy, f_dist)
		local key = wx .. "," .. wy .. "," .. wz
		if seen[key] then
			return
		end
		seen[key] = true
		local np = {x = wx, y = wy, z = wz}
		local node = core.get_node_or_nil(np)
		if not node or node.name == "air" or node.name == "ignore" then
			return
		end

		if is_foliage_node(node.name) then
			if not pname or pname == "" or not core.is_protected(np, pname) then
				local drops = core.get_node_drops(node.name, "")
				core.remove_node(np)
				crushed = true
				crushed_cols[wx .. "," .. wz] = true
				if dy <= 0 and f_dist <= hull_under_max_f then
					crushed_under = true
				end
				if drops and math.random() < 0.25 then
					for _, d in ipairs(drops) do
						core.add_item(np, d)
					end
				end
				core.add_particlespawner({
					amount = 3,
					time = 0.05,
					minpos = vector.subtract(np, 0.3),
					maxpos = vector.add(np, 0.3),
					minvel = {x = -2, y = 1, z = -2},
					maxvel = {x = 2, y = 3, z = 2},
					minexptime = 0.3,
					maxexptime = 0.6,
					minsize = 1.4,
					maxsize = 2.6,
					texture = "ztd05_smoke_particle.png",
				})
			end
		elseif is_snow_node(node.name) then
			local col_key = wx .. "," .. wz
			if snow_blocked and dy >= 1 and dy <= 3 and f_dist >= 0.4 then
				if not pname or pname == "" or not core.is_protected(np, pname) then
					core.remove_node(np)
				end
			elseif crushed_cols[col_key] then
				if not pname or pname == "" or not core.is_protected(np, pname) then
					core.remove_node(np)
				end
			elseif dy >= 1 or dy == -2 then
				local below_node = core.get_node_or_nil({x = wx, y = wy - 1, z = wz})
				if below_node then
					if is_foliage_node(below_node.name) then
						if not pname or pname == "" or not core.is_protected(np, pname) then
							core.remove_node(np)
							crushed_under = true
						end
					elseif dy >= 1 and (below_node.name == "air" or is_snow_node(below_node.name)) then
						if not pname or pname == "" or not core.is_protected(np, pname) then
							core.remove_node(np)
						end
					end
				end
			end
		end
	end

	for f = -3.15, max_f, 0.75 do
		local dy_start = (f <= hull_under_max_f) and min_dy_under or 0
		for s = -2.35, 2.35, 0.75 do
			for dy = dy_start, max_dy do
				local wx = math.floor(pos.x + fwd.x * f + right.x * s + 0.5)
				local wy = math.floor(pos.y + 0.15 + dy + 0.5)
				local wz = math.floor(pos.z + fwd.z * f + right.z * s + 0.5)
				try_crush_node(wx, wy, wz, dy, f)
			end
		end
	end

	if crushed_under and min_dy_under > -6 then
		for f = -3.15, hull_under_max_f, 0.75 do
			for s = -2.35, 2.35, 0.75 do
				for dy = -6, -3 do
					local wx = math.floor(pos.x + fwd.x * f + right.x * s + 0.5)
					local wy = math.floor(pos.y + 0.15 + dy + 0.5)
					local wz = math.floor(pos.z + fwd.z * f + right.z * s + 0.5)
					try_crush_node(wx, wy, wz, dy, f)
				end
			end
		end
	end

	if mdir and math.abs(mdir.x * fwd.x + mdir.z * fwd.z) < 0.92 then
		for f = -2.0, 3.8, 0.75 do
			for s = -2.35, 2.35, 0.75 do
				for dy = min_dy_under, max_dy do
					local wx = math.floor(pos.x + mdir.x * f + mright.x * s + 0.5)
					local wy = math.floor(pos.y + 0.15 + dy + 0.5)
					local wz = math.floor(pos.z + mdir.z * f + mright.z * s + 0.5)
					try_crush_node(wx, wy, wz, dy, f)
				end
			end
		end
	end

	if crushed and (tank.tree_sound_cd or 0) <= 0 then
		tank.tree_sound_cd = 0.25
		ztd05_vn16.play_sound("ztd05_reload", pos, 0.55, 22)
	end
end

-- Prevent breaking blocks, placing objects, dropping items, or altering inventory while inside ZTD-05
local function is_ztd05_occupant(player)
	if not player or not player:is_player() then
		return false
	end
	local pname = player:get_player_name()
	return ztd05_vn16.active_drivers[pname] ~= nil or ztd05_vn16.active_passengers[pname] ~= nil
end

local orig_node_dig = core.node_dig
function core.node_dig(pos, node, digger)
	if is_ztd05_occupant(digger) then
		return
	end
	return orig_node_dig(pos, node, digger)
end

local orig_item_place = core.item_place
function core.item_place(itemstack, placer, pointed_thing, param2)
	if is_ztd05_occupant(placer) then
		return itemstack, nil
	end
	return orig_item_place(itemstack, placer, pointed_thing, param2)
end

local orig_item_place_node = core.item_place_node
function core.item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
	if is_ztd05_occupant(placer) then
		return itemstack, nil
	end
	return orig_item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
end

local orig_item_drop = core.item_drop
function core.item_drop(itemstack, dropper, pos)
	if is_ztd05_occupant(dropper) then
		return itemstack
	end
	return orig_item_drop(itemstack, dropper, pos)
end

core.register_allow_player_inventory_action(function(player, action, inventory, inventory_info)
	if is_ztd05_occupant(player) then
		return 0
	end
end)

-- Main ZTD-05 / VN16 Amphibious Tank Entity
core.register_entity("ztd05_vn16:vehicle", {
	initial_properties = {
		physical = true,
		collide_with_objects = true,
		hp_max = ztd05_vn16.MAX_HP,
		visual = "mesh",
		mesh = "ztd05_vn16.obj",
		textures = {"ztd05_hull.png"},
		backface_culling = false,
		visual_size = {x = 15, y = 15, z = 15},
		collisionbox = DEFAULT_CBOX,
		selectionbox = {-2.2, 0.0, -2.3, 2.2, 3.0, 2.5},
		stepheight = 2.15,
	},

	hp = ztd05_vn16.MAX_HP,
	fuel = ztd05_vn16.MAX_FUEL,
	bullets = ztd05_vn16.MAX_BULLETS,
	shells = ztd05_vn16.MAX_SHELLS,
	driver_name = "",
	passengers = nil,
	passenger_chase_frac = nil,
	passenger_last_back = nil,
	passenger_prev_ctrl = nil,
	active_weapon = "cannon",
	scope_active = false,
	chase_cam = false,
	in_water = false,
	cannon_cd = 0,
	mg_cd = 0,
	hud_timer = 0,
	aim_hud_timer = 0,
	engine_timer = 0,
	wake_timer = 0,
	fuel_warn_cd = 0,
	cam_warn_cd = 0,
	cam_obstruct_time = 0,
	tree_sound_cd = 0,
	menu_touch_cd = 0,
	prev_ctrl = nil,

	on_activate = function(self, staticdata)
		self.object:set_acceleration({x = 0, y = -14.0, z = 0})
		self.object:set_armor_groups({fleshy = 35})
		self.passengers = {}
		self.passenger_chase_frac = {}
		self.passenger_last_back = {}
		self.passenger_prev_ctrl = {}
		self.last_cbox = nil
		apply_tank_cbox(self, DEFAULT_CBOX)
		self.object:set_properties({
			stepheight = 2.15,
		})
		if staticdata and staticdata ~= "" then
			local data = core.deserialize(staticdata)
			if type(data) == "table" then
				self.hp = data.hp or ztd05_vn16.MAX_HP
				self.fuel = data.fuel or ztd05_vn16.MAX_FUEL
				self.bullets = data.bullets or ztd05_vn16.MAX_BULLETS
				self.shells = data.shells or ztd05_vn16.MAX_SHELLS
			end
		end
		self.object:set_hp(self.hp)
		self.prev_ctrl = {}
	end,

	get_staticdata = function(self)
		return core.serialize({
			hp = self.hp,
			fuel = self.fuel,
			bullets = self.bullets,
			shells = self.shells,
		})
	end,

	on_deactivate = function(self)
		if self.driver_name ~= "" then
			ztd05_vn16.eject_driver(self)
		end
		eject_all_passengers(self)
	end,

	on_rightclick = function(self, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		local cname = clicker:get_player_name()
		if self.driver_name == cname then
			fire_active_weapon(self, clicker)
			return
		end
		if is_passenger_in_tank(self, cname) then
			return
		end
		if ztd05_vn16.active_drivers[cname] or ztd05_vn16.active_passengers[cname] then
			return
		end
		if self.driver_name == "" then
			mount_driver(self, clicker)
		else
			local slot = find_free_passenger_slot(self)
			if slot then
				mount_passenger(self, clicker, slot)
			else
				core.chat_send_player(cname, S("Vehicle is full (driver + 3 passengers)."))
			end
		end
	end,

	on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir, damage)
		if puncher and puncher:is_player() then
			local pname = puncher:get_player_name()
			local wielded = puncher:get_wielded_item()
			local wname = wielded:get_name()

			if puncher:get_player_control().sneak then
				if self.driver_name ~= "" or count_passengers(self) > 0 then
					core.chat_send_player(pname, S("Cannot pick up the vehicle while someone is inside."))
					return true
				end
				local pos = self.object:get_pos()
				if pos and core.is_protected(pos, pname) then
					core.chat_send_player(pname, S("Area is protected."))
					return true
				end

				local item = ItemStack("ztd05_vn16:vehicle")
				local meta = item:get_meta()
				meta:set_string("hp", tostring(math.floor(self.hp)))
				meta:set_string("fuel", tostring(math.floor(self.fuel * 10) / 10))
				meta:set_string("bullets", tostring(self.bullets))
				meta:set_string("shells", tostring(self.shells))
				meta:set_string("description", ztd05_vn16.build_vehicle_description(
					self.hp, self.fuel, self.bullets, self.shells))

				local inv = puncher:get_inventory()
				if inv:room_for_item("main", item) then
					inv:add_item("main", item)
				elseif pos then
					core.add_item(pos, item)
				end

				ztd05_vn16.play_sound("ztd05_reload", pos or puncher:get_pos(), 0.8, 20)
				core.chat_send_player(pname, S("ZTD-05 / VN16 picked up into inventory."))
				self.object:remove()
				return true
			end

			if military_fuel.is_fuel_item(wname) then
				if self.fuel < ztd05_vn16.MAX_FUEL then
					local val = military_fuel.get_fuel_value(wname)
					self.fuel = math.min(ztd05_vn16.MAX_FUEL, self.fuel + val)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					ztd05_vn16.play_sound("ztd05_reload", self.object:get_pos(), 0.8, 20)
					local pct = math.floor((self.fuel / ztd05_vn16.MAX_FUEL) * 100 + 0.5)
					core.chat_send_player(pname, S("Vehicle refueled! Fuel: @1%", pct))
				else
					core.chat_send_player(pname, S("Fuel tank is already full."))
				end
				return true
			elseif wname == "ztd05_vn16:ammo_box" then
				if self.bullets < ztd05_vn16.MAX_BULLETS then
					self.bullets = math.min(ztd05_vn16.MAX_BULLETS, self.bullets + 100)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					ztd05_vn16.play_sound("ztd05_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("Bullets reloaded! Bullets: @1/@2", self.bullets, ztd05_vn16.MAX_BULLETS))
				else
					core.chat_send_player(pname, S("Bullet magazine is already full."))
				end
				return true
			elseif wname == "ztd05_vn16:shell" then
				if self.shells < ztd05_vn16.MAX_SHELLS then
					self.shells = math.min(ztd05_vn16.MAX_SHELLS, self.shells + 4)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					ztd05_vn16.play_sound("ztd05_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("Shells loaded! Shells: @1/@2", self.shells, ztd05_vn16.MAX_SHELLS))
				else
					core.chat_send_player(pname, S("Shell rack is already full."))
				end
				return true
			end
		end

		local dmg = damage or 0
		if dmg > 0 then
			self.hp = self.hp - math.max(1, math.floor(dmg * 0.5))
			self.object:set_hp(math.max(1, self.hp))
			if self.hp <= 0 then
				local pos = self.object:get_pos()
				ztd05_vn16.eject_driver(self)
				eject_all_passengers(self)
				if pos then
					ztd05_vn16.explode(pos, puncher, self.object)
				end
				self.object:remove()
			end
		end
		return true
	end,

	on_step = function(self, dtime)
		self.cannon_cd = math.max(0, self.cannon_cd - dtime)
		self.mg_cd = math.max(0, self.mg_cd - dtime)
		self.fuel_warn_cd = math.max(0, self.fuel_warn_cd - dtime)
		self.cam_warn_cd = math.max(0, (self.cam_warn_cd or 0) - dtime)
		self.tree_sound_cd = math.max(0, (self.tree_sound_cd or 0) - dtime)
		self.menu_touch_cd = math.max(0, (self.menu_touch_cd or 0) - dtime)

		local pos = self.object:get_pos()
		if not pos then
			return
		end

		local yaw = self.object:get_yaw() or 0
		local wstate = get_water_state(pos, yaw, self.driver_name ~= "" and self.driver_name or self.last_driver_name or "")
		self.in_water = wstate.in_water

		-- Buoyancy controller: floats halfway in water (~1.05m submerged) both unmanned & driven
		if wstate.floating ~= self.was_floating then
			self.was_floating = wstate.floating
			if wstate.floating then
				self.object:set_acceleration({x = 0, y = 0, z = 0})
			else
				self.object:set_acceleration({x = 0, y = -14.0, z = 0})
			end
		end

		self.tree_touch_timer = (self.tree_touch_timer or 0.08) + dtime

		-- Update up to 3 invisible passengers (3P chase camera + Sneak exit) regardless of driver state
		if self.passengers then
			for i = 1, ztd05_vn16.MAX_PASSENGERS do
				local pname = self.passengers[i]
				if pname then
					local pobj = core.get_player_by_name(pname)
					if not pobj or not pobj:is_player() or pobj:get_attach() ~= self.object then
						eject_passenger(self, pname, false)
					else
						local pctrl = pobj:get_player_control()
						local pprev = (self.passenger_prev_ctrl and self.passenger_prev_ctrl[pname]) or {}
						if pctrl.sneak and not pprev.sneak then
							eject_passenger(self, pname, true)
						else
							local look_yaw = pobj:get_look_horizontal() or yaw
							local target_frac = compute_chase_target_frac(pos, look_yaw)
							local cur_frac = (self.passenger_chase_frac and self.passenger_chase_frac[pname]) or 1.0
							local cam_blend = (target_frac < cur_frac) and math.min(1, 18.0 * dtime) or math.min(1, 6.0 * dtime)
							self.passenger_chase_frac = self.passenger_chase_frac or {}
							self.passenger_chase_frac[pname] = cur_frac + (target_frac - cur_frac) * cam_blend
							local new_back, new_up = get_chase_offsets_for_frac(self.passenger_chase_frac[pname])
							self.passenger_last_back = self.passenger_last_back or {}
							if math.abs(new_back - (self.passenger_last_back[pname] or -999)) > 0.14 then
								self.passenger_last_back[pname] = new_back
								pobj:set_eye_offset({x = 0, y = new_up * 10, z = -new_back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
							end
							enforce_mineclonia_camera_state(self, pobj, true)
							self.passenger_prev_ctrl = self.passenger_prev_ctrl or {}
							self.passenger_prev_ctrl[pname] = {sneak = pctrl.sneak}
						end
					end
				end
			end
		end

		if self.driver_name == "" then
			apply_tank_cbox(self, DEFAULT_CBOX)
			local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
			local vy = cur_vel.y
			if wstate.floating and wstate.target_float_y then
				vy = math.max(-4.5, math.min(5.0, (wstate.target_float_y - pos.y) * 6.5))
			end
			if math.abs(vy) > 1.0 or self.tree_touch_timer >= 0.12 then
				self.tree_touch_timer = 0
				crush_foliage_on_contact(self, pos, yaw, nil, self.last_driver_name or "", 5.45, vy, false, false)
			end
			self.object:set_velocity({x = cur_vel.x * 0.8, y = vy, z = cur_vel.z * 0.8})
			return
		end

		local driver = core.get_player_by_name(self.driver_name)
		if not driver or not driver:is_player() or driver:get_attach() ~= self.object then
			ztd05_vn16.eject_driver(self, driver)
			return
		end

		local ctrl = driver:get_player_control()
		local prev = self.prev_ctrl or {}

		-- Exit vehicle with Sneak
		if ctrl.sneak and not prev.sneak then
			ztd05_vn16.eject_driver(self, driver)
			return
		end

		-- Open Control & Resupply Menu via dedicated Aux1 / E button
		if ctrl.aux1 and not prev.aux1 then
			ztd05_vn16.show_control_panel(self, driver)
		end

		-- Toggle Telescopic Sight with Zoom / Z
		if ctrl.zoom and not prev.zoom then
			ztd05_vn16.toggle_scope(self, driver)
		end

		-- Direct clickable HUD Hotbar Buttons (Slots 2..5)
		local widx = driver:get_wield_index()
		if widx ~= self.last_wield_idx then
			self.last_wield_idx = widx
			if widx == 2 then
				ztd05_vn16.toggle_scope(self, driver)
			elseif widx == 3 then
				ztd05_vn16.toggle_weapon(self, driver)
			elseif widx == 4 then
				ztd05_vn16.toggle_camera_mode(self, driver)
			elseif widx == 5 then
				self.menu_touch_cd = 0.35
				ztd05_vn16.show_control_panel(self, driver)
			end
		end

		if ctrl.LMB or ctrl.RMB then
			if widx == 5 then
				local fresh_tap = (ctrl.LMB and not prev.LMB) or (ctrl.RMB and not prev.RMB)
				if fresh_tap and self.menu_touch_cd <= 0 then
					self.menu_touch_cd = 0.35
					ztd05_vn16.show_control_panel(self, driver)
				end
			else
				fire_active_weapon(self, driver)
			end
		end

		-- Amphibious mobility: ZTD-05 moves & turns on water at the EXACT SAME speed as on land!
		local phys = driver:get_physics_override()
		local base_player_speed = 4.0 * ((phys and phys.speed) or 1.0)
		local tank_speed = base_player_speed * 3.0

		local aim_yaw = driver:get_look_horizontal() or yaw
		local angle_diff = ((aim_yaw - yaw + math.pi) % (2 * math.pi)) - math.pi
		local max_turn = 10.5 * dtime
		if math.abs(angle_diff) <= max_turn then
			yaw = aim_yaw
		elseif angle_diff > 0 then
			yaw = yaw + max_turn
		else
			yaw = yaw - max_turn
		end
		self.object:set_yaw(yaw)

		local fwd_input = (ctrl.up and 1 or 0) - (ctrl.down and 1 or 0)
		local strafe_input = (ctrl.right and 1 or 0) - (ctrl.left and 1 or 0)

		local aim_dir = core.yaw_to_dir(aim_yaw)
		local aim_right = {x = aim_dir.z, y = 0, z = -aim_dir.x}
		local move_vec = {
			x = aim_dir.x * fwd_input + aim_right.x * strafe_input,
			y = 0,
			z = aim_dir.z * fwd_input + aim_right.z * strafe_input,
		}
		local move_len = math.sqrt(move_vec.x * move_vec.x + move_vec.z * move_vec.z)

		local safe_front_z = update_tank_collisionbox(self, pos, yaw, aim_yaw, driver)
		update_1p_safe_camera(self, pos, driver, aim_yaw, dtime, safe_front_z)

		local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local vy = cur_vel.y
		if wstate.floating and wstate.target_float_y then
			vy = math.max(-4.5, math.min(5.0, (wstate.target_float_y - pos.y) * 6.5))
		end

		local hor_speed = math.sqrt(cur_vel.x * cur_vel.x + cur_vel.z * cur_vel.z)
		local moving = false
		local on_foliage = has_foliage_under_vehicle(pos, aim_yaw, self.driver_name, safe_front_z)

		if move_len > 0 then
			self.move_time = (self.move_time or 0) + dtime
			if self.fuel > 0 then
				local move_dir = {x = move_vec.x / move_len, y = 0, z = move_vec.z / move_len}
				local snow_blocked = (self.move_time >= 0.14) and (hor_speed < tank_speed * 0.45)
				crush_foliage_on_contact(self, pos, aim_yaw, move_dir, self.driver_name, safe_front_z, vy, on_foliage, snow_blocked)

				-- Gentle bow-lift assist when climbing smoothly from deep water onto a shoreline bank
				if wstate.floating and self.move_time >= 0.15 and hor_speed < tank_speed * 0.40 then
					local shore_probe = {
						x = math.floor(pos.x + move_dir.x * 2.1 + 0.5),
						y = math.floor((wstate.water_surface_y or pos.y) + 0.15),
						z = math.floor(pos.z + move_dir.z * 2.1 + 0.5),
					}
					if is_solid_non_crushable(shore_probe, self.driver_name)
							and not is_wall_over_two_blocks(shore_probe.x, shore_probe.y, shore_probe.z, math.floor(wstate.water_surface_y or pos.y), move_dir, self.driver_name) then
						vy = math.max(vy, 3.8)
					end
				end

				local speed_mult = 1.0
				if fwd_input < 0 and strafe_input == 0 then
					speed_mult = 0.80
				elseif fwd_input == 0 and strafe_input ~= 0 then
					speed_mult = 0.88
				end

				local step_dist = tank_speed * speed_mult * math.max(dtime, 0.05)
				if is_1p_camera_blocked(self, pos, driver, move_dir, step_dist) then
					self.object:set_velocity({x = 0, y = vy, z = 0})
				else
					moving = true
					local target_vx = move_dir.x * tank_speed * speed_mult
					local target_vz = move_dir.z * tank_speed * speed_mult
					local blend = math.min(1, 11.5 * dtime)
					local vx = cur_vel.x + (target_vx - cur_vel.x) * blend
					local vz = cur_vel.z + (target_vz - cur_vel.z) * blend
					self.object:set_velocity({x = vx, y = vy, z = vz})
					self.fuel = math.max(0, self.fuel - (0.45 * dtime))
				end
			else
				if math.abs(vy) > 1.0 or on_foliage or (self.tree_touch_timer or 0) >= 0.08 then
					self.tree_touch_timer = 0
					crush_foliage_on_contact(self, pos, aim_yaw, nil, self.driver_name, math.max(5.45, safe_front_z or 5.45), vy, on_foliage, false)
				end
				self.object:set_velocity({x = 0, y = vy, z = 0})
				if self.fuel_warn_cd <= 0 then
					self.fuel_warn_cd = 4.0
					core.chat_send_player(self.driver_name, S("Out of fuel! Refuel the vehicle with military gasoline."))
				end
			end
		else
			self.move_time = 0
			local vel_dir = (hor_speed > 0.35) and {x = cur_vel.x / hor_speed, y = 0, z = cur_vel.z / hor_speed} or nil
			if vel_dir or math.abs(vy) > 1.0 or on_foliage or (self.tree_touch_timer or 0) >= 0.08 then
				self.tree_touch_timer = 0
				crush_foliage_on_contact(self, pos, aim_yaw, vel_dir, self.driver_name, math.max(5.45, safe_front_z or 5.45), vy, on_foliage, false)
			end
			if hor_speed > 0.25 and is_1p_camera_mode(self) then
				local vel_dir_brake = {x = cur_vel.x / hor_speed, y = 0, z = cur_vel.z / hor_speed}
				local step_dist = hor_speed * math.max(dtime, 0.05)
				if is_1p_camera_blocked(self, pos, driver, vel_dir_brake, step_dist) then
					self.object:set_velocity({x = 0, y = vy, z = 0})
				else
					local brake = math.max(0, 1 - 10.0 * dtime)
					self.object:set_velocity({x = cur_vel.x * brake, y = vy, z = cur_vel.z * brake})
				end
			else
				local brake = math.max(0, 1 - 10.0 * dtime)
				self.object:set_velocity({x = cur_vel.x * brake, y = vy, z = cur_vel.z * brake})
			end
		end

		-- Engine rumble & exhaust smoke while moving
		self.engine_timer = self.engine_timer + dtime
		if moving and self.engine_timer >= 0.85 then
			self.engine_timer = 0
			ztd05_vn16.play_sound("ztd05_engine", pos, 0.35, 28)
			local back = core.yaw_to_dir(yaw + math.pi)
			core.add_particle({
				pos = {x = pos.x + back.x * 2.9, y = pos.y + 1.65, z = pos.z + back.z * 2.9},
				velocity = {x = back.x * 1.5, y = 1.8, z = back.z * 1.5},
				expirationtime = 0.7,
				size = 3.2,
				texture = "ztd05_smoke_particle.png",
			})
		end

		-- Twin stern waterjet wake particles when swimming/driving in water
		self.wake_timer = (self.wake_timer or 0) + dtime
		if wstate.in_water and moving and self.wake_timer >= 0.14 then
			self.wake_timer = 0
			local back = core.yaw_to_dir(yaw + math.pi)
			local right = {x = -back.z, y = 0, z = back.x}
			local wy_surf = wstate.water_surface_y or (pos.y + 0.9)
			for _, side in ipairs({-0.68, 0.68}) do
				core.add_particlespawner({
					amount = 4,
					time = 0.08,
					minpos = {x = pos.x + back.x * 3.1 + right.x * side - 0.25, y = wy_surf - 0.08, z = pos.z + back.z * 3.1 + right.z * side - 0.25},
					maxpos = {x = pos.x + back.x * 3.1 + right.x * side + 0.25, y = wy_surf + 0.12, z = pos.z + back.z * 3.1 + right.z * side + 0.25},
					minvel = {x = back.x * 3.0 - 0.8, y = 0.8, z = back.z * 3.0 - 0.8},
					maxvel = {x = back.x * 5.2 + 0.8, y = 2.1, z = back.z * 5.2 + 0.8},
					minexptime = 0.35,
					maxexptime = 0.7,
					minsize = 2.0,
					maxsize = 3.8,
					texture = "ztd05_water_wake.png",
				})
			end
		end

		-- Anti-collision raycast update in Far Chase camera mode
		local chase_obstructed = false
		if self.chase_cam and not self.scope_active then
			local target_frac = compute_chase_target_frac(pos, aim_yaw)
			local cur_frac = self.chase_frac or 1.0
			local cam_blend = (target_frac < cur_frac) and math.min(1, 18.0 * dtime) or math.min(1, 6.0 * dtime)
			self.chase_frac = cur_frac + (target_frac - cur_frac) * cam_blend
			local new_back, new_up = get_chase_offsets(self)
			if math.abs(new_back - (self.last_cam_back or -999)) > 0.14 then
				self.last_cam_back = new_back
				driver:set_eye_offset({x = 0, y = new_up * 10, z = -new_back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
			end
			if target_frac <= 0.86 or new_back <= 4.4 then
				chase_obstructed = true
			end
		end

		if ztd05_vn16.is_3p_aim(self) then
			self.aim_hud_timer = (self.aim_hud_timer or 0) + dtime
			if self.aim_hud_timer >= 0.05 then
				self.aim_hud_timer = 0
				ztd05_vn16.update_3p_aim_hud(self, driver)
			end

			if is_3p_camera_obstructed(self, pos, driver, chase_obstructed, moving, hor_speed) then
				self.cam_obstruct_time = (self.cam_obstruct_time or 0) + dtime
				if self.cam_obstruct_time >= 0.15 and (self.cam_warn_cd or 0) <= 0 then
					self.cam_warn_cd = 10.0
					self.cam_obstruct_time = 0
					core.chat_send_player(self.driver_name, core.colorize("#FF4444",
						S("Warning: Switch to first-person mode because you are passing through dense terrain and it may affect visual quality.")))
				end
			else
				self.cam_obstruct_time = math.max(0, (self.cam_obstruct_time or 0) - dtime * 0.4)
			end
		else
			self.cam_obstruct_time = 0
		end

		enforce_mineclonia_camera_state(self, driver)

		self.hud_timer = self.hud_timer + dtime
		if self.hud_timer >= 0.15 then
			self.hud_timer = 0
			ztd05_vn16.update_hud(self, driver)
		end

		self.prev_ctrl = {
			sneak = ctrl.sneak,
			jump = ctrl.jump,
			aux1 = ctrl.aux1,
			zoom = ctrl.zoom,
			LMB = ctrl.LMB,
			RMB = ctrl.RMB,
		}
	end,
})

-- Handle Interactive Touch Panel Formspec Actions
core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= "ztd05_vn16:panel" then
		return false
	end
	local pname = player:get_player_name()
	local tank = ztd05_vn16.active_drivers[pname]
	if not tank or not tank.object or not tank.object:get_pos() then
		return true
	end

	if fields.btn_scope then
		ztd05_vn16.toggle_scope(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_weapon then
		ztd05_vn16.toggle_weapon(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_cam then
		ztd05_vn16.toggle_camera_mode(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_refuel then
		try_refuel_from_inv(tank, player)
		ztd05_vn16.update_hud(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_bullets then
		try_rearm_bullets_from_inv(tank, player)
		ztd05_vn16.update_hud(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_shells then
		try_rearm_shells_from_inv(tank, player)
		ztd05_vn16.update_hud(tank, player)
		ztd05_vn16.show_control_panel(tank, player)
	elseif fields.btn_exit then
		core.close_formspec(pname, "ztd05_vn16:panel")
		ztd05_vn16.eject_driver(tank, player)
	end
	return true
end)

-- Armored Immunity Inside ZTD-05 / VN16 Hull
core.register_on_player_hpchange(function(player, hp_change, reason)
	if hp_change < 0 and ztd05_vn16.is_player_protected(player) then
		return 0, true
	end
	return hp_change
end, true)

core.register_on_leaveplayer(function(player)
	local pname = player:get_player_name()
	local tank = ztd05_vn16.active_drivers[pname]
	if tank then
		ztd05_vn16.eject_driver(tank, player)
	end
	local ptank = ztd05_vn16.active_passengers[pname]
	if ptank then
		eject_passenger(ptank, pname, true)
	end
end)

core.register_on_dieplayer(function(player)
	local pname = player:get_player_name()
	local tank = ztd05_vn16.active_drivers[pname]
	local ptank = ztd05_vn16.active_passengers[pname]
	if tank then
		ztd05_vn16.eject_driver(tank, player)
	elseif ptank then
		eject_passenger(ptank, pname, false)
	else
		restore_tank_hotbar(player)
	end
end)

core.register_on_joinplayer(function(player)
	local meta = player:get_meta()
	if meta:get_string("ztd05_in_vehicle") == "1"
			or meta:get_string("ztd05_saved_hotbar") ~= ""
			or meta:get_string("ztd05_orig_vsize") ~= ""
			or meta:get_string("ztd05_orig_nametag") ~= "" then
		cleanup_player_view(player)
	else
		restore_tank_hotbar(player)
	end
end)

local watchdog_timer = 0
core.register_globalstep(function(dtime)
	watchdog_timer = watchdog_timer + dtime
	if watchdog_timer < 0.5 then
		return
	end
	watchdog_timer = 0
	for pname, tank in pairs(ztd05_vn16.active_drivers) do
		local player = core.get_player_by_name(pname)
		local valid_tank = tank and tank.object and tank.object:get_pos() ~= nil
		if not player or not player:is_player() or not valid_tank or player:get_attach() ~= tank.object then
			if player and player:is_player() then
				cleanup_player_view(player)
			else
				ztd05_vn16.active_drivers[pname] = nil
			end
			if tank then
				tank.driver_name = ""
			end
		end
	end
	for pname, tank in pairs(ztd05_vn16.active_passengers) do
		local player = core.get_player_by_name(pname)
		local valid_tank = tank and tank.object and tank.object:get_pos() ~= nil
		if not player or not player:is_player() or not valid_tank or player:get_attach() ~= tank.object then
			if player and player:is_player() then
				cleanup_player_view(player)
			else
				ztd05_vn16.active_passengers[pname] = nil
			end
			if tank and tank.passengers then
				for i = 1, ztd05_vn16.MAX_PASSENGERS do
					if tank.passengers[i] == pname then
						tank.passengers[i] = nil
					end
				end
			end
		end
	end
end)

core.register_chatcommand("ztd05", {
	description = S("ZTD-05 Control & Resupply Panel"),
	func = function(name)
		local player = core.get_player_by_name(name)
		local tank = ztd05_vn16.active_drivers[name]
		if player and tank then
			ztd05_vn16.show_control_panel(tank, player)
			return true
		end
		return false
	end,
})

-- Guard Mineclonia FOV/sprint modifiers from overriding ZTD-05 camera while inside
core.register_on_mods_loaded(function()
	if mcl_fovapi then
		for _, fn_name in ipairs({"apply_fov_effects", "update_fov", "apply_fov", "add_modifier", "remove_modifier"}) do
			local orig = mcl_fovapi[fn_name]
			if type(orig) == "function" then
				mcl_fovapi[fn_name] = function(player, ...)
					if player and player.is_player and player:is_player() and is_ztd05_occupant(player) then
						return
					end
					return orig(player, ...)
				end
			end
		end
	end
	if mcl_sprint and type(mcl_sprint.set_sprinting) == "function" then
		local orig_sprint = mcl_sprint.set_sprinting
		mcl_sprint.set_sprinting = function(player, sprinting, ...)
			if player and player.is_player and player:is_player() and is_ztd05_occupant(player) then
				return orig_sprint(player, false, ...)
			end
			return orig_sprint(player, sprinting, ...)
		end
	end
end)
