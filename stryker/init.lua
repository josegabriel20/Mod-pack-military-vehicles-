-- stryker/init.lua
-- Stryker 8x8 Armored Vehicle: 11 crew seats inside closed hull, animated 8x8 wheels & steering,
-- 360° CROWS turret & elevating gun, role hierarchy & /stryker command, tree crushing, water stall physics

local S = core.get_translator("stryker")
local modpath = core.get_modpath("stryker")

stryker = stryker or {}
stryker.MAX_HP = 320
stryker.MAX_FUEL = 100
stryker.MAX_BULLETS = 500
stryker.MAX_GRENADES = 48
stryker.MAX_PASSENGERS = 9
stryker.RETICLE_Y_3P = 0.37
stryker.CHASE_FOV_MULT = 1.18
stryker.DRIVER_1P_Z_DEFAULT = 4.65 -- from seat_driver (z=+1.65) -> +6.30 ahead of hull center (well clear of +3.30 nose, inside 6.75 cbox)
stryker.DRIVER_1P_Y_DEFAULT = 0.0
stryker.active_crew = {}

dofile(modpath .. "/compat.lua")
dofile(modpath .. "/weapons.lua")
dofile(modpath .. "/hud.lua")
dofile(modpath .. "/crafts.lua")

local CHASE_BACK = 5.4
local CHASE_UP = 3.8
local CHASE_MIN_FRAC = 0.42
local HULL_HALF_W = 1.50
local HULL_BACK_Z = 3.20
local HULL_FRONT_3P = 3.30
local HULL_FRONT_1P = 6.75
local DEFAULT_CBOX = {-1.50, 0.0, -3.20, 1.50, 2.75, 3.30}

local CONTROL_ITEMS = {
	"stryker:btn_fire",
	"stryker:btn_scope",
	"stryker:btn_weapon",
	"stryker:btn_cam",
	"stryker:btn_menu",
	"stryker:btn_exit",
}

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
		wield_image = "stryker_blank.png",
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

register_hud_button_item("stryker:btn_fire", S("Fire Active RWS Weapon"), "stryker_btn_fire.png")
register_hud_button_item("stryker:btn_scope", S("Toggle Telescopic Sight"), "stryker_btn_scope.png")
register_hud_button_item("stryker:btn_weapon", S("Switch: .50 MG / 40mm GL"), "stryker_btn_weapon.png")
register_hud_button_item("stryker:btn_cam", S("Toggle Camera (1P / 3P Chase)"), "stryker_btn_cam.png")
register_hud_button_item("stryker:btn_exit", S("Exit Stryker Vehicle"), "stryker_btn_exit.png")
register_hud_button_item("stryker:btn_menu", S("Stryker Control Panel"), "stryker_btn_menu.png", function(player)
	local pname = player:get_player_name()
	local veh = stryker.active_crew[pname]
	if veh and (veh.menu_touch_cd or 0) <= 0 then
		veh.menu_touch_cd = 0.35
		stryker.show_control_panel(veh, player)
	end
end)
register_hud_button_item("stryker:slot_lock", "", "stryker_blank.png")

local function equip_role_hotbar(player, role)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local inv = player:get_inventory()
	local hotbar_cap = math.min(inv:get_size("main") or 8, 10)

	if meta:get_string("stryker_saved_hotbar") == "" then
		local saved = {}
		for i = 1, hotbar_cap do
			saved[i] = inv:get_stack("main", i):to_string()
		end
		meta:set_string("stryker_saved_hotbar", core.serialize(saved))
	end

	local role_slots
	if role == "driver" then
		-- Driver: Camera & Menu ONLY (zero weapon controls!)
		role_slots = {"stryker:btn_cam", "stryker:btn_menu"}
	elseif role == "gunner" then
		-- Gunner: Fire, Scope, Switch Weapon, Camera, Menu
		role_slots = {"stryker:btn_fire", "stryker:btn_scope", "stryker:btn_weapon", "stryker:btn_cam", "stryker:btn_menu"}
	else
		-- Passenger: Menu, Exit ONLY (3P Chase camera only)
		role_slots = {"stryker:btn_menu", "stryker:btn_exit"}
	end

	for i = 1, hotbar_cap do
		inv:set_stack("main", i, ItemStack(role_slots[i] or "stryker:slot_lock"))
	end
	player:set_wielded_item(ItemStack(role_slots[1]))
end

local function is_control_item(itemname)
	for _, cname in ipairs(CONTROL_ITEMS) do
		if itemname == cname or itemname == "stryker:slot_lock" then
			return true
		end
	end
	return false
end

local function restore_vehicle_hotbar(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local inv = player:get_inventory()
	local hotbar_cap = math.min(inv:get_size("main") or 8, 10)
	local raw = meta:get_string("stryker_saved_hotbar")

	if raw ~= "" then
		local saved = core.deserialize(raw)
		if type(saved) == "table" then
			for i = 1, hotbar_cap do
				inv:set_stack("main", i, ItemStack(saved[i] or ""))
			end
		end
		meta:set_string("stryker_saved_hotbar", "")
	else
		for i = 1, hotbar_cap do
			local st = inv:get_stack("main", i)
			if is_control_item(st:get_name()) then
				inv:set_stack("main", i, ItemStack(""))
			end
		end
	end
end

local function sanitize_visual_size(vs)
	if type(vs) ~= "table" or (vs.x or 0) <= 0.05 or (vs.y or 0) <= 0.05 then
		return {x = 1, y = 1, z = 1}
	end
	return {x = vs.x, y = vs.y, z = vs.z or vs.x}
end

local function save_and_hide_player_appearance(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local existing_vs = meta:get_string("stryker_orig_vsize")
	local parsed_vs = (existing_vs ~= "" and core.deserialize(existing_vs)) or nil
	if not parsed_vs or (parsed_vs.x or 0) <= 0.05 or (parsed_vs.y or 0) <= 0.05 then
		local props = player:get_properties()
		meta:set_string("stryker_orig_vsize", core.serialize(sanitize_visual_size(props and props.visual_size)))
	end

	if meta:get_string("stryker_orig_nametag") == "" and player.get_nametag_attributes then
		local nt = player:get_nametag_attributes()
		if type(nt) == "table" then
			meta:set_string("stryker_orig_nametag", core.serialize(nt))
		else
			meta:set_string("stryker_orig_nametag", core.serialize({text = player:get_player_name()}))
		end
	end

	player:set_properties({visual_size = {x = 0, y = 0, z = 0}})
	if player.set_nametag_attributes then
		player:set_nametag_attributes({
			text = " ",
			color = {a = 0, r = 255, g = 255, b = 255},
			bgcolor = {a = 0, r = 0, g = 0, b = 0},
		})
	end
end

local function restore_player_appearance(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw_vs = meta:get_string("stryker_orig_vsize")
	local vs = sanitize_visual_size(raw_vs ~= "" and core.deserialize(raw_vs) or nil)
	player:set_properties({visual_size = vs})
	meta:set_string("stryker_orig_vsize", "")

	local raw_nt = meta:get_string("stryker_orig_nametag")
	if raw_nt ~= "" and player.set_nametag_attributes then
		local nt = core.deserialize(raw_nt)
		if type(nt) == "table" then
			player:set_nametag_attributes(nt)
		else
			player:set_nametag_attributes({text = player:get_player_name()})
		end
	elseif player.set_nametag_attributes then
		player:set_nametag_attributes({text = player:get_player_name()})
	end
	meta:set_string("stryker_orig_nametag", "")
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

function stryker.get_chase_offsets(veh, role, pname)
	local frac = 1.0
	if role == "driver" then
		frac = veh.driver_chase_frac or 1.0
	elseif role == "gunner" then
		frac = veh.gunner_chase_frac or 1.0
	elseif veh.passenger_chase_frac and pname then
		frac = veh.passenger_chase_frac[pname] or 1.0
	end
	local back = CHASE_BACK * frac
	local up = 2.0 + (CHASE_UP - 2.0) * math.min(1.0, (frac - CHASE_MIN_FRAC) / (1.0 - CHASE_MIN_FRAC) * 0.75 + 0.25)
	return back, up
end

local function compute_chase_target_frac(veh, seat_local, look_yaw)
	local origin = stryker.hull_local_to_world(veh, {x = seat_local.x, y = seat_local.y + 1.5, z = seat_local.z})
	local look_horiz = core.yaw_to_dir(look_yaw or (veh.object:get_yaw() or 0))
	local full_cam = {
		x = origin.x - look_horiz.x * CHASE_BACK,
		y = origin.y + CHASE_UP,
		z = origin.z - look_horiz.z * CHASE_BACK,
	}
	local desired_vec = vector.subtract(full_cam, origin)
	local desired_len = vector.length(desired_vec)
	if desired_len < 0.5 then
		return 1.0
	end
	local ray = core.raycast(origin, full_cam, false, false)
	for pointed in ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local hit_dist = vector.distance(origin, pointed.intersection_point or pointed.under)
				return math.max(CHASE_MIN_FRAC, math.min(1.0, (hit_dist - 0.90) / desired_len))
			end
		end
	end
	return 1.0
end

local function apply_fov(veh, player)
	if not veh or not player or not player:is_player() then
		return
	end
	local role = stryker.get_actor_role(veh, player)
	if not role then
		return
	end
	local pname = player:get_player_name()
	local chase_on = (role == "driver" and veh.driver_chase_cam)
		or (role == "gunner" and veh.gunner_chase_cam)
		or (role == "passenger")
	if role == "gunner" and veh.gunner_scope_active then
		player:set_fov(0.32, true, 0.12)
	elseif chase_on then
		player:set_fov(stryker.CHASE_FOV_MULT, true, 0.15)
	else
		player:set_fov(0, false, 0.12)
	end
end

local function get_seat_bone_name(role, p_idx)
	if role == "driver" then
		return "seat_driver", stryker.BONE_POS.seat_driver
	elseif role == "gunner" then
		return "seat_gunner", stryker.BONE_POS.seat_gunner
	else
		local idx = math.max(1, math.min(stryker.MAX_PASSENGERS, p_idx or 1))
		return "seat_passenger_" .. tostring(idx), stryker.BONE_POS.passengers[idx]
	end
end

local function apply_seat_transform(veh, player, preserve_attach)
	if not veh or not player or not player:is_player() then
		return
	end
	local role, p_idx = stryker.get_actor_role(veh, player)
	if not role then
		return
	end
	local pname = player:get_player_name()
	local bone_name = get_seat_bone_name(role, p_idx)

	if not preserve_attach and player:get_attach() then
		player:set_detach()
	end
	if not preserve_attach or player:get_attach() ~= veh.object then
		player:set_attach(veh.object, bone_name, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, false)
	end

	save_and_hide_player_appearance(player)
	player:hud_set_flags({
		hotbar = true,
		wielditem = false,
		crosshair = false,
	})
	if player.set_bone_override then
		player:set_bone_override("Arm_Right", nil)
		player:set_bone_override("Arm_Left", nil)
		if stryker.is_mcl_or_supavoxel() then
			player:set_bone_override("Wield_Item", nil)
		end
	end
	set_mcl_player_attached(player, true)

	if role == "driver" then
		veh.driver_1p_z = nil
		veh.driver_1p_y = nil
		veh.last_driver_1p_z = nil
		veh.last_driver_1p_y = nil
		if veh.driver_chase_cam then
			local back, up = stryker.get_chase_offsets(veh, "driver", pname)
			veh.driver_last_cam_back = back
			player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
		else
			veh.driver_1p_z = stryker.DRIVER_1P_Z_DEFAULT
			veh.driver_1p_y = stryker.DRIVER_1P_Y_DEFAULT
			veh.last_driver_1p_z = stryker.DRIVER_1P_Z_DEFAULT
			veh.last_driver_1p_y = stryker.DRIVER_1P_Y_DEFAULT
			player:set_eye_offset(
				{x = 0, y = stryker.DRIVER_1P_Y_DEFAULT * 10, z = stryker.DRIVER_1P_Z_DEFAULT * 10},
				{x = 0, y = 32, z = -180},
				{x = 0, y = 26, z = 100}
			)
		end
	elseif role == "gunner" then
		if veh.gunner_chase_cam and not veh.gunner_scope_active then
			local back, up = stryker.get_chase_offsets(veh, "gunner", pname)
			veh.gunner_last_cam_back = back
			player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
		else
			-- 1P RWS CROWS elevated optical sight well above roof, turret & antennas (clears hull in 360°)
			local oz = veh.gunner_scope_active and 14 or 12
			local oy = 20
			player:set_eye_offset({x = 0, y = oy, z = oz}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 100})
		end
	else
		local back, up = stryker.get_chase_offsets(veh, "passenger", pname)
		veh.passenger_last_back = veh.passenger_last_back or {}
		veh.passenger_last_back[pname] = back
		player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
	end
end

local function enforce_mineclonia_camera_state(veh, player)
	if not veh or not player or not player:is_player() or not stryker.is_mineclonia() then
		return
	end
	set_mcl_player_attached(player, true)
	apply_fov(veh, player)
	if player.hud_get_flags then
		local flags = player:hud_get_flags()
		if flags and (flags.crosshair ~= false or flags.wielditem ~= false) then
			player:hud_set_flags({hotbar = true, wielditem = false, crosshair = false})
		end
	end
end

-- Helper to consume an item from main inventory or hidden saved hotbar
local function take_item_including_saved_hotbar(player, itemname)
	local inv = player:get_inventory()
	local stack = ItemStack(itemname .. " 1")
	if inv:contains_item("main", stack) then
		inv:remove_item("main", stack)
		return true
	end
	local meta = player:get_meta()
	local raw = meta:get_string("stryker_saved_hotbar")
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
						meta:set_string("stryker_saved_hotbar", core.serialize(saved))
						return true
					end
				end
			end
		end
	end
	return false
end

local function try_refuel_from_inv(veh, player)
	if stryker.get_actor_role(veh, player) ~= "driver" then
		core.chat_send_player(player:get_player_name(), S("Only the driver can refuel from inside the vehicle."))
		return false
	end
	if veh.fuel >= stryker.MAX_FUEL then
		core.chat_send_player(player:get_player_name(), S("Fuel tank is already full."))
		return false
	end
	for itemname, val in pairs(military_fuel.registered_fuels) do
		if take_item_including_saved_hotbar(player, itemname) then
			veh.fuel = math.min(stryker.MAX_FUEL, veh.fuel + val)
			stryker.play_sound("stryker_reload", veh.object:get_pos(), 0.8, 20)
			local pct = math.floor((veh.fuel / stryker.MAX_FUEL) * 100 + 0.5)
			core.chat_send_player(player:get_player_name(), S("Stryker refueled! Fuel: @1%", pct))
			return true
		end
	end
	core.chat_send_player(player:get_player_name(), S("No compatible fuel item in your inventory."))
	return false
end

local function try_rearm_bullets_from_inv(veh, player)
	if stryker.get_actor_role(veh, player) ~= "gunner" then
		core.chat_send_player(player:get_player_name(), S("Only the gunner can reload weapons."))
		return false
	end
	if veh.bullets >= stryker.MAX_BULLETS then
		core.chat_send_player(player:get_player_name(), S("Bullet magazine is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "stryker:ammo_box") then
		veh.bullets = math.min(stryker.MAX_BULLETS, veh.bullets + 100)
		stryker.play_sound("stryker_reload", veh.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(), S("Bullets reloaded! .50 Cal: @1/@2", veh.bullets, stryker.MAX_BULLETS))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No .50 Cal ammo box in your inventory."))
	return false
end

local function try_rearm_grenades_from_inv(veh, player)
	if stryker.get_actor_role(veh, player) ~= "gunner" then
		core.chat_send_player(player:get_player_name(), S("Only the gunner can reload weapons."))
		return false
	end
	if veh.grenades >= stryker.MAX_GRENADES then
		core.chat_send_player(player:get_player_name(), S("40mm grenade hopper is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "stryker:grenade_box") then
		veh.grenades = math.min(stryker.MAX_GRENADES, veh.grenades + 8)
		stryker.play_sound("stryker_reload", veh.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(), S("40mm grenades loaded! Grenades: @1/@2", veh.grenades, stryker.MAX_GRENADES))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No 40mm grenade box in your inventory."))
	return false
end

-- Cleanup / Mount / Eject Crew
local function cleanup_player_view(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	stryker.active_crew[pname] = nil
	if player:get_attach() then
		player:set_detach()
	end
	restore_player_appearance(player)
	player:set_eye_offset({x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0})
	player:set_fov(0, false, 0)
	player:hud_set_flags({
		wielditem = true,
		crosshair = true,
	})
	if player.set_bone_override then
		player:set_bone_override("Arm_Right", nil)
		player:set_bone_override("Arm_Left", nil)
		if stryker.is_mcl_or_supavoxel() then
			player:set_bone_override("Wield_Item", nil)
		end
	end
	set_mcl_player_attached(player, false)
	if mcl_fovapi and type(mcl_fovapi.apply_fov_effects) == "function" then
		pcall(mcl_fovapi.apply_fov_effects, player)
	end
	restore_vehicle_hotbar(player)
	player:get_meta():set_string("stryker_in_veh", "")
	stryker.remove_hud(player)
	core.close_formspec(pname, "stryker:panel")
end

local function eject_player_by_name(veh, pname, teleport_outside)
	if not veh or not pname or pname == "" then
		return
	end
	local role, p_idx
	if veh.driver_name == pname then
		role = "driver"
		veh.driver_name = ""
		veh.driver_scope = false
		veh.driver_1p_z = nil
		veh.driver_1p_y = nil
		veh.last_driver_1p_z = nil
		veh.last_driver_1p_y = nil
		if veh.object then
			veh.last_cbox = nil
			veh.object:set_properties({collisionbox = DEFAULT_CBOX})
		end
	elseif veh.gunner_name == pname then
		role = "gunner"
		veh.gunner_name = ""
		veh.gunner_scope_active = false
	elseif veh.passengers then
		for i = 1, stryker.MAX_PASSENGERS do
			if veh.passengers[i] == pname then
				role = "passenger"
				p_idx = i
				veh.passengers[i] = nil
				break
			end
		end
	end
	if veh.prev_ctrls then
		veh.prev_ctrls[pname] = nil
	end
	if veh.last_wield_idxs then
		veh.last_wield_idxs[pname] = nil
	end
	if veh.passenger_chase then
		veh.passenger_chase[pname] = nil
	end
	if veh.passenger_chase_frac then
		veh.passenger_chase_frac[pname] = nil
	end

	local player = core.get_player_by_name(pname)
	if player and player:is_player() then
		cleanup_player_view(player)
		if teleport_outside ~= false then
			local tpos = veh.object and veh.object:get_pos()
			if tpos then
				local yaw = veh.object:get_yaw() or 0
				local side_sign = (role == "gunner") and -1 or 1
				local side_x = math.cos(yaw) * 2.85 * side_sign
				local side_z = math.sin(yaw) * 2.85 * side_sign
				if role == "passenger" and p_idx then
					local fwd = core.yaw_to_dir(yaw)
					side_x = -fwd.x * (3.8 + (p_idx % 3) * 0.4)
					side_z = -fwd.z * (3.8 + (p_idx % 3) * 0.4)
				end
				player:set_pos({x = tpos.x + side_x, y = tpos.y + 0.55, z = tpos.z + side_z})
			end
		end
	else
		stryker.active_crew[pname] = nil
	end
end

local function eject_all_crew(veh)
	if not veh then
		return
	end
	if veh.driver_name and veh.driver_name ~= "" then
		eject_player_by_name(veh, veh.driver_name, true)
	end
	if veh.gunner_name and veh.gunner_name ~= "" then
		eject_player_by_name(veh, veh.gunner_name, true)
	end
	if veh.passengers then
		for i = 1, stryker.MAX_PASSENGERS do
			if veh.passengers[i] then
				eject_player_by_name(veh, veh.passengers[i], true)
			end
		end
	end
end

local function mount_player_role(veh, player, role, requested_slot)
	if not veh or not player or not player:is_player() then
		return false, S("Invalid vehicle or player.")
	end
	local pname = player:get_player_name()

	-- If already inside a different Stryker, disallow without exiting first
	local existing_veh = stryker.active_crew[pname]
	if existing_veh and existing_veh ~= veh then
		return false, S("Exit your current vehicle first.")
	end

	-- Validate requested seat availability BEFORE mutating current seat
	local target_p_slot = nil
	if role == "driver" then
		if veh.driver_name == pname then
			return false, S("You are already in the driver seat.")
		end
		if veh.driver_name ~= "" then
			return false, S("Driver seat is already occupied!")
		end
	elseif role == "gunner" then
		if veh.gunner_name == pname then
			return false, S("You are already in the gunner turret seat.")
		end
		if veh.gunner_name ~= "" then
			return false, S("Gunner RWS seat is already occupied!")
		end
	elseif role == "passenger" then
		veh.passengers = veh.passengers or {}
		if requested_slot and requested_slot >= 1 and requested_slot <= stryker.MAX_PASSENGERS then
			if veh.passengers[requested_slot] == pname then
				return false, S("You are already in passenger seat #@1.", requested_slot)
			elseif veh.passengers[requested_slot] ~= nil then
				return false, S("Passenger seat #@1 is already occupied!", requested_slot)
			end
			target_p_slot = requested_slot
		else
			for i = 1, stryker.MAX_PASSENGERS do
				if not veh.passengers[i] then
					target_p_slot = i
					break
				end
			end
			if not target_p_slot then
				return false, S("All passenger seats (9/9) are occupied!")
			end
		end
	else
		return false, S("Invalid role. Use driver, gunner, or passenger.")
	end

	-- If already inside THIS Stryker, vacate current slot without dropping outside
	if existing_veh == veh then
		if veh.driver_name == pname then
			veh.driver_name = ""
			veh.driver_1p_z = nil
			veh.driver_1p_y = nil
			veh.last_driver_1p_z = nil
			veh.last_driver_1p_y = nil
		elseif veh.gunner_name == pname then
			veh.gunner_name = ""
			veh.gunner_scope_active = false
		elseif veh.passengers then
			for i = 1, stryker.MAX_PASSENGERS do
				if veh.passengers[i] == pname then
					veh.passengers[i] = nil
					break
				end
			end
		end
		if player:get_attach() then
			player:set_detach()
		end
	end

	local c = player:get_player_control() or {}
	veh.prev_ctrls = veh.prev_ctrls or {}
	veh.prev_ctrls[pname] = {
		sneak = c.sneak, jump = c.jump, aux1 = c.aux1, zoom = c.zoom, LMB = c.LMB, RMB = c.RMB,
	}
	veh.last_wield_idxs = veh.last_wield_idxs or {}
	veh.menu_touch_cd = 0

	if role == "driver" then
		veh.driver_name = pname
		veh.last_driver_name = pname
		veh.driver_chase_cam = veh.driver_chase_cam or false
		veh.driver_chase_frac = compute_chase_target_frac(veh, stryker.BONE_POS.seat_driver, veh.object:get_yaw() or 0)
		veh.driver_last_cam_back = nil
		if veh.gunner_name == "" then
			local init_yaw = player:get_look_horizontal() or (veh.object:get_yaw() or 0)
			local init_pitch = math.max(-0.35, math.min(1.00, -(player:get_look_vertical() or 0)))
			veh.turret_yaw = init_yaw
			veh.gun_pitch = init_pitch
			veh.last_sent_turret = nil
			veh.last_sent_pitch = nil
		end
	elseif role == "gunner" then
		veh.gunner_name = pname
		veh.gunner_weapon = veh.gunner_weapon or "mg"
		veh.gunner_scope_active = false
		veh.gunner_chase_cam = veh.gunner_chase_cam or false
		local init_yaw = player:get_look_horizontal() or (veh.object:get_yaw() or 0)
		local init_pitch = math.max(-0.35, math.min(1.00, -(player:get_look_vertical() or 0)))
		veh.turret_yaw = init_yaw
		veh.gun_pitch = init_pitch
		veh.last_sent_turret = nil
		veh.last_sent_pitch = nil
		veh.gunner_chase_frac = compute_chase_target_frac(veh, stryker.BONE_POS.seat_gunner, init_yaw)
		veh.gunner_last_cam_back = nil
	else
		veh.passengers[target_p_slot] = pname
		veh.passenger_chase = veh.passenger_chase or {}
		veh.passenger_chase_frac = veh.passenger_chase_frac or {}
		veh.passenger_chase[pname] = true
		veh.passenger_chase_frac[pname] = compute_chase_target_frac(veh, stryker.BONE_POS.passengers[target_p_slot], veh.object:get_yaw() or 0)
	end

	stryker.active_crew[pname] = veh
	player:get_meta():set_string("stryker_in_veh", "1")
	equip_role_hotbar(player, role)
	veh.last_wield_idxs[pname] = player:get_wield_index() or 1
	apply_seat_transform(veh, player)
	apply_fov(veh, player)
	stryker.update_hud(veh, player)
	stryker.play_sound("stryker_reload", veh.object:get_pos(), 0.7, 20)

	if role == "driver" then
		core.chat_send_player(pname, S("Entered Stryker as Driver (armored hull, driving & fuel control)."))
	elseif role == "gunner" then
		core.chat_send_player(pname, S("Entered Stryker as RWS Gunner (.50 MG & 40mm Grenade Launcher)."))
	else
		core.chat_send_player(pname, S("Entered Stryker as Passenger #@1 (armored troop bay).", target_p_slot))
	end
	return true
end

function stryker.toggle_camera_mode(veh, player)
	if not veh or not player or not player:is_player() then
		return
	end
	local role, p_idx = stryker.get_actor_role(veh, player)
	if not role then
		return
	end
	local pname = player:get_player_name()
	local look_yaw = player:get_look_horizontal() or (veh.object and veh.object:get_yaw()) or 0

	if role == "driver" then
		veh.driver_chase_cam = not veh.driver_chase_cam
		if veh.driver_chase_cam then
			veh.driver_chase_frac = compute_chase_target_frac(veh, stryker.BONE_POS.seat_driver, look_yaw)
			veh.driver_last_cam_back = nil
		end
	elseif role == "gunner" then
		veh.gunner_chase_cam = not veh.gunner_chase_cam
		if veh.gunner_chase_cam then
			veh.gunner_chase_frac = compute_chase_target_frac(veh, stryker.BONE_POS.seat_gunner, look_yaw)
			veh.gunner_last_cam_back = nil
		end
	else
		-- Passengers have 3P chase camera only
		return
	end

	apply_seat_transform(veh, player, true)
	apply_fov(veh, player)
	stryker.play_sound("stryker_click", veh.object:get_pos(), 0.8, 16)
	stryker.update_hud(veh, player)
end

function stryker.toggle_scope(veh, player)
	if not veh or not player or stryker.get_actor_role(veh, player) ~= "gunner" then
		return
	end
	veh.gunner_scope_active = not veh.gunner_scope_active
	apply_seat_transform(veh, player, true)
	apply_fov(veh, player)
	stryker.play_sound("stryker_click", veh.object:get_pos(), 0.8, 16)
	stryker.update_hud(veh, player)
end

function stryker.toggle_weapon(veh, player)
	if not veh or not player or stryker.get_actor_role(veh, player) ~= "gunner" then
		return
	end
	veh.gunner_weapon = (veh.gunner_weapon == "gl") and "mg" or "gl"
	stryker.play_sound("stryker_click", veh.object:get_pos(), 0.8, 16)
	stryker.update_hud(veh, player)
end

-- Water & Tree/Snow Physics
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

local function check_vehicle_water(pos)
	local p_top = {x = pos.x, y = pos.y + 1.85, z = pos.z}
	local p_half = {x = pos.x, y = pos.y + 1.15, z = pos.z}
	local p_mid = {x = pos.x, y = pos.y + 0.55, z = pos.z}
	local p_low = {x = pos.x, y = pos.y + 0.1, z = pos.z}
	local p_under = {x = pos.x, y = pos.y - 0.35, z = pos.z}
	local flooded = is_water_node(core.get_node(p_half).name)
		or is_water_node(core.get_node(p_top).name)
	local in_water = flooded
		or is_water_node(core.get_node(p_mid).name)
		or is_water_node(core.get_node(p_low).name)
	local water_below = is_water_node(core.get_node(p_under).name)
	return in_water or water_below, water_below, flooded
end

local function is_tree_node(nodename)
	if not nodename or nodename == "air" or nodename == "ignore" then
		return false
	end
	local def = core.registered_nodes[nodename]
	if not def or not def.groups then
		return false
	end
	return (def.groups.tree or 0) > 0
		or (def.groups.leaves or 0) > 0
		or (def.groups.leafdecay or 0) > 0
		or (def.groups.log or 0) > 0
		or (def.groups.sapling or 0) > 0
		or (def.groups.trunk or 0) > 0
		or (def.groups.bamboo or 0) > 0
		or (def.groups.mushroom_block or 0) > 0
		or nodename:find("mangrove_roots") ~= nil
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

local function is_solid_non_crushable(np, pname)
	local node = core.get_node_or_nil(np)
	local def = node and core.registered_nodes[node.name]
	if not def or not def.walkable then
		return false
	end
	if (is_tree_node(node.name) or is_snow_node(node.name))
			and (pname == "" or not core.is_protected(np, pname)) then
		return false
	end
	return true
end

local function has_tree_under_veh(pos, yaw, pname, front_reach)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local max_f = math.max(3.5, front_reach or 3.5)
	for f = -3.3, max_f, 0.90 do
		for s = -1.7, 1.7, 0.85 do
			for _, dy in ipairs({-2, -1, 0}) do
				local np = {
					x = math.floor(pos.x + fwd.x * f + right.x * s + 0.5),
					y = math.floor(pos.y + 0.15 + dy + 0.5),
					z = math.floor(pos.z + fwd.z * f + right.z * s + 0.5),
				}
				local node = core.get_node_or_nil(np)
				if node and is_tree_node(node.name) and (not pname or pname == "" or not core.is_protected(np, pname)) then
					return true
				end
			end
		end
	end
	return false
end

local function crush_trees_on_contact(veh, pos, yaw, move_dir, pname, front_reach, vy, on_tree, snow_blocked)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local mlen = move_dir and math.sqrt(move_dir.x * move_dir.x + move_dir.z * move_dir.z) or 0
	local mdir = (mlen > 0.01) and {x = move_dir.x / mlen, y = 0, z = move_dir.z / mlen} or nil
	local mright = mdir and {x = mdir.z, y = 0, z = -mdir.x} or nil
	local max_f = math.max(3.6, front_reach or 3.6)
	local crushed = false
	local crushed_under = false
	local crushed_cols = {}
	local seen = {}
	local min_dy_under = ((vy and math.abs(vy) > 1.0) or on_tree) and -6 or -2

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
		if is_tree_node(node.name) then
			if not pname or pname == "" or not core.is_protected(np, pname) then
				local drops = core.get_node_drops(node.name, "")
				core.remove_node(np)
				crushed = true
				crushed_cols[wx .. "," .. wz] = true
				if dy <= 0 and f_dist <= max_f then
					crushed_under = true
				end
				if drops and math.random() < 0.35 then
					for _, d in ipairs(drops) do
						core.add_item(np, d)
					end
				end
				core.add_particlespawner({
					amount = 4,
					time = 0.05,
					minpos = vector.subtract(np, 0.3),
					maxpos = vector.add(np, 0.3),
					minvel = {x = -2, y = 1, z = -2},
					maxvel = {x = 2, y = 3, z = 2},
					minexptime = 0.3,
					maxexptime = 0.7,
					minsize = 1.5,
					maxsize = 3.0,
					texture = "stryker_smoke_particle.png",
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
					if is_tree_node(below_node.name) then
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

	for f = -3.45, max_f, 0.75 do
		local dy_start = (f <= max_f) and min_dy_under or 0
		for s = -1.85, 1.85, 0.75 do
			for dy = dy_start, 3 do
				local wx = math.floor(pos.x + fwd.x * f + right.x * s + 0.5)
				local wy = math.floor(pos.y + 0.15 + dy + 0.5)
				local wz = math.floor(pos.z + fwd.z * f + right.z * s + 0.5)
				try_crush_node(wx, wy, wz, dy, f)
			end
		end
	end

	if crushed_under and min_dy_under > -6 then
		for f = -3.45, max_f, 0.75 do
			for s = -1.85, 1.85, 0.75 do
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
		for f = -2.4, 3.6, 0.75 do
			for s = -1.85, 1.85, 0.75 do
				for dy = min_dy_under, 3 do
					local wx = math.floor(pos.x + mdir.x * f + mright.x * s + 0.5)
					local wy = math.floor(pos.y + 0.15 + dy + 0.5)
					local wz = math.floor(pos.z + mdir.z * f + mright.z * s + 0.5)
					try_crush_node(wx, wy, wz, dy, f)
				end
			end
		end
	end

	if crushed and (veh.tree_sound_cd or 0) <= 0 then
		veh.tree_sound_cd = 0.25
		stryker.play_sound("stryker_reload", pos, 0.65, 24)
	end
end

-- Adaptive Collisionbox & Safe Driver 1P Visor Camera (mirrors M1A2C Tank logic)
local function is_1p_camera_mode(veh, driver)
	return driver ~= nil and not veh.driver_chase_cam
end

local function is_wall_over_two_blocks(nx, ny, nz, ground_y, move_dir, pname)
	local top_y = ny
	for dy = 1, 5 do
		if is_solid_non_crushable({x = nx, y = ny + dy, z = nz}, pname) then
			top_y = ny + dy
		else
			break
		end
	end
	if (top_y - ground_y) < 3 then
		return false
	end
	if not move_dir then
		return true
	end
	local best_front = ground_y
	for back_step = 1, 2 do
		local bx = math.floor(nx - move_dir.x * back_step + 0.5)
		local bz = math.floor(nz - move_dir.z * back_step + 0.5)
		if bx ~= nx or bz ~= nz then
			local col_top = ground_y
			for sy = ground_y, top_y do
				if is_solid_non_crushable({x = bx, y = sy, z = bz}, pname) then
					col_top = sy
				end
			end
			if col_top > best_front then
				best_front = col_top
			end
		end
	end
	return (top_y - best_front) >= 3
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
	local min_ny = math.floor(pos.y + 1.95 + 0.5)
	local max_ny = math.floor(pos.y + 2.85 + 0.5)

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

local function apply_veh_cbox(veh, cbox)
	local last = veh.last_cbox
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
	veh.last_cbox = q
	veh.object:set_properties({collisionbox = q})
end

local function update_veh_collisionbox(veh, pos, yaw, aim_yaw, driver)
	if not veh or not veh.object or not pos then
		return HULL_FRONT_3P
	end
	if not driver or not is_1p_camera_mode(veh, driver) then
		apply_veh_cbox(veh, DEFAULT_CBOX)
		veh.safe_front_z = HULL_FRONT_3P
		return HULL_FRONT_3P
	end

	local orient_yaw = aim_yaw or yaw or 0
	local fwd = core.yaw_to_dir(orient_yaw)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local pname = (driver.is_player and driver:is_player()) and driver:get_player_name() or (veh.driver_name or "")
	local safe_f = HULL_FRONT_1P
	local ground_y = math.floor(pos.y - 0.1 + 0.5)
	local fwd_voxel_half = 0.5 * (math.abs(fwd.x) + math.abs(fwd.z))

	-- 1) Climbable slopes: retract front nose before upper steps block stepheight=1.65
	for _, d in ipairs({1.4, 2.0, 2.6, 3.2, 3.8, 4.4, 5.0, 5.6, 6.2, 6.8}) do
		if d > safe_f then
			break
		end
		local slope_hit = false
		for _, s in ipairs({-1.35, -0.70, 0, 0.70, 1.35}) do
			local sx = math.floor(pos.x + fwd.x * d + right.x * s + 0.5)
			local sz = math.floor(pos.z + fwd.z * d + right.z * s + 0.5)
			for dy = 2, 4 do
				local ny = ground_y + dy
				if is_solid_non_crushable({x = sx, y = ny, z = sz}, pname)
						and not is_wall_over_two_blocks(sx, ny, sz, ground_y, fwd, pname) then
					local face_dist = ((sx - pos.x) * fwd.x + (sz - pos.z) * fwd.z) - fwd_voxel_half
					safe_f = math.min(safe_f, math.max(2.90, face_dist - 0.15))
					slope_hit = true
					break
				end
			end
			if slope_hit then
				break
			end
		end
	end

	-- 2) Prevent extended collisionbox from embedding into walls/pillars when turning
	for _, s in ipairs({0, -0.70, 0.70, -1.35, 1.35}) do
		for _, ry in ipairs({pos.y + 2.25, pos.y + 2.75}) do
			local r_start = {x = pos.x + fwd.x * 1.1 + right.x * s, y = ry, z = pos.z + fwd.z * 1.1 + right.z * s}
			local r_end = {x = pos.x + fwd.x * (safe_f + 0.25) + right.x * s, y = ry, z = pos.z + fwd.z * (safe_f + 0.25) + right.z * s}
			local ray = core.raycast(r_start, r_end, false, false)
			for pointed in ray do
				if pointed.type == "node" then
					local np = pointed.under
					if is_solid_non_crushable(np, pname) then
						local hit_pt = pointed.intersection_point or np
						local hdist = 1.1 + vector.distance(r_start, hit_pt)
						if hdist < HULL_FRONT_1P - 0.50 then
							safe_f = math.min(safe_f, math.max(2.90, hdist - 0.12))
						end
						break
					end
				end
			end
		end
	end

	-- 3) Fit rotated AABB cleanly inside narrow corridors
	local candidate_f = safe_f
	local min_x, min_z, max_x, max_z = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, candidate_f)
	if candidate_f > 3.30 and aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
		for _, try_f in ipairs({5.8, 4.8, 3.8, 3.30, 2.90}) do
			if try_f < candidate_f then
				local tx1, tz1, tx2, tz2 = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, try_f)
				candidate_f = try_f
				min_x, min_z, max_x, max_z = tx1, tz1, tx2, tz2
				if try_f <= 3.00 or not aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
					break
				end
			end
		end
	end

	apply_veh_cbox(veh, {min_x, 0.0, min_z, max_x, 2.85, max_z})
	veh.safe_front_z = candidate_f
	return candidate_f
end

local function update_driver_1p_camera(veh, pos, driver, aim_yaw, dtime, safe_front_z)
	if not veh or not driver or veh.driver_chase_cam then
		return
	end
	local base_z = stryker.DRIVER_1P_Z_DEFAULT
	local base_y = stryker.DRIVER_1P_Y_DEFAULT
	local max_allowed_z = math.min(base_z, math.max(0.85, (safe_front_z or HULL_FRONT_1P) - 2.00))

	local seat_w = stryker.hull_local_to_world(veh, stryker.BONE_POS.seat_driver)
	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local eye_base_y = seat_w.y + eye_h
	local origin_y = eye_base_y + base_y
	local look_horiz = core.yaw_to_dir(aim_yaw)
	local look_right = {x = look_horiz.z, y = 0, z = -look_horiz.x}
	local max_scan = max_allowed_z + 0.55
	local pname = driver:get_player_name()

	local min_hit = nil
	for _, vo in ipairs({0, -0.35, 0.35}) do
		for _, s in ipairs({0, -0.55, 0.55}) do
			local r_start = {
				x = seat_w.x + look_right.x * s,
				y = origin_y + vo,
				z = seat_w.z + look_right.z * s,
			}
			local r_end = {
				x = r_start.x + look_horiz.x * max_scan,
				y = origin_y + vo,
				z = r_start.z + look_horiz.z * max_scan,
			}
			local ray = core.raycast(r_start, r_end, false, false)
			for pointed in ray do
				if pointed.type == "node" and is_solid_non_crushable(pointed.under, pname) then
					local hit_pt = pointed.intersection_point or pointed.under
					local d = vector.distance(r_start, hit_pt)
					if not min_hit or d < min_hit then
						min_hit = d
					end
					break
				end
			end
		end
	end

	local target_z = max_allowed_z
	if min_hit and min_hit < max_scan then
		target_z = math.max(0.85, math.min(max_allowed_z, min_hit - 0.75))
	end

	local cur_z = veh.driver_1p_z or base_z
	if target_z < cur_z then
		cur_z = target_z
	else
		local blend = math.min(1, 10.0 * dtime)
		cur_z = cur_z + (target_z - cur_z) * blend
		if math.abs(base_z - cur_z) < 0.05 and max_allowed_z >= base_z - 0.05 then
			cur_z = base_z
		end
	end

	-- Elevate cleanly above 3.05m hull/RWS/antenna whenever retracted near nose (cur_z < 2.40)
	local cur_y = base_y
	if cur_z < 2.40 then
		cur_y = 1.95
		local check_x = seat_w.x + look_horiz.x * cur_z
		local check_z = seat_w.z + look_horiz.z * cur_z
		for cy = 1, 2 do
			if is_solid_non_crushable({
				x = math.floor(check_x + 0.5),
				y = math.floor(eye_base_y + cur_y + 0.5) + cy - 1,
				z = math.floor(check_z + 0.5),
			}, pname) then
				cur_y = base_y
				break
			end
		end
	end

	veh.driver_1p_z = cur_z
	veh.driver_1p_y = cur_y
	if math.abs(cur_z - (veh.last_driver_1p_z or base_z)) > 0.04
			or math.abs(cur_y - (veh.last_driver_1p_y or base_y)) > 0.04 then
		veh.last_driver_1p_z = cur_z
		veh.last_driver_1p_y = cur_y
		driver:set_eye_offset({x = 0, y = cur_y * 10, z = cur_z * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 100})
	end
end

local function is_1p_camera_blocked(veh, pos, driver, move_dir, step_dist)
	if not is_1p_camera_mode(veh, driver) or not move_dir then
		return false
	end
	local cam_pos = stryker.get_camera_eye_pos(veh, driver)
	if not cam_pos then
		return false
	end
	local pname = driver:get_player_name()
	local forward_reach = 1.15 + step_dist
	local perp_limit_sq = 1.15 * 1.15
	local ground_y = math.floor(pos.y - 0.1 + 0.5)
	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local base_eye_y = pos.y + 1.05 + eye_h
	local min_ny = math.max(ground_y + 2, math.floor(math.min(cam_pos.y, base_eye_y) - 0.50 + 0.5))
	local max_ny = math.floor(math.max(cam_pos.y, base_eye_y) + 0.45 + 0.5)
	if max_ny < min_ny then
		return false
	end

	local end_x = cam_pos.x + move_dir.x * forward_reach
	local end_z = cam_pos.z + move_dir.z * forward_reach
	local min_nx = math.floor(math.min(cam_pos.x, end_x) - 1.15 + 0.5)
	local max_nx = math.floor(math.max(cam_pos.x, end_x) + 1.15 + 0.5)
	local min_nz = math.floor(math.min(cam_pos.z, end_z) - 1.15 + 0.5)
	local max_nz = math.floor(math.max(cam_pos.z, end_z) + 1.15 + 0.5)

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
								and is_wall_over_two_blocks(nx, ny, nz, ground_y, move_dir, pname) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

-- Animate 8x8 Wheels (rolling + front 4-wheel multi-axle steering) and RWS Turret + Gun
local WHEEL_RADIUS = 0.52
local FRONT_STEER_WHEELS = {
	wheel_fl1 = 1.00,
	wheel_fr1 = 1.00,
	wheel_fl2 = 0.52,
	wheel_fr2 = 0.52,
}
local ALL_WHEELS = {
	"wheel_fl1", "wheel_fr1", "wheel_fl2", "wheel_fr2",
	"wheel_rl1", "wheel_rr1", "wheel_rl2", "wheel_rr2",
}

local function update_skeletal_animations(veh, dtime, hull_yaw, fwd_signed_speed, steer_rad)
	if not veh or not veh.object or not veh.object.set_bone_override then
		return
	end

	-- 1) Wheel roll & 4-wheel steering
	local roll_step = (fwd_signed_speed / WHEEL_RADIUS) * dtime
	veh.wheel_roll_rad = ((veh.wheel_roll_rad or 0) + roll_step) % (2 * math.pi)
	local target_steer = math.max(-0.48, math.min(0.48, steer_rad or 0))
	veh.wheel_steer_rad = (veh.wheel_steer_rad or 0) + (target_steer - (veh.wheel_steer_rad or 0)) * math.min(1, 12.0 * dtime)

	local r = veh.wheel_roll_rad
	local s = veh.wheel_steer_rad
	if math.abs(r - (veh.last_sent_roll or -999)) > 0.03 or math.abs(s - (veh.last_sent_steer or -999)) > 0.02 then
		veh.last_sent_roll = r
		veh.last_sent_steer = s
		for _, wname in ipairs(ALL_WHEELS) do
			local mult = FRONT_STEER_WHEELS[wname] or 0.0
			veh.object:set_bone_override(wname, {
				rotation = {
					vec = vector.new(r, -s * mult, 0),
					absolute = true,
				},
			})
		end
	end

	-- 2) CROWS RWS Turret 360° Yaw & Gun Elevation Pitch
	-- Gunner has priority; when gunner seat is empty, RWS follows driver's look direction,
	-- and smoothly centers to hull forward when unmanned.
	local gunner = (veh.gunner_name ~= "") and core.get_player_by_name(veh.gunner_name) or nil
	local driver = (veh.driver_name ~= "") and core.get_player_by_name(veh.driver_name) or nil
	local tyaw = veh.turret_yaw or hull_yaw
	local pitch = veh.gun_pitch or 0

	local target_yaw = hull_yaw
	local target_pitch = 0
	local has_aim_actor = false

	if gunner and gunner:is_player() then
		has_aim_actor = true
		target_yaw = gunner:get_look_horizontal() or tyaw
		local aim_d = stryker.get_aim_dir(veh, gunner)
		if stryker.is_3p_aim(veh, gunner) then
			local aim3p = stryker.compute_3p_aim(veh, gunner)
			if aim3p and aim3p.aim_pt and not aim3p.hit_sky then
				local trunnion = stryker.hull_local_to_world(veh, {
					x = stryker.BONE_POS.turret.x,
					y = stryker.BONE_POS.turret.y + stryker.BONE_POS.gun.y,
					z = stryker.BONE_POS.turret.z,
				})
				local to_tgt = vector.subtract(aim3p.aim_pt, trunnion)
				local thlen = math.sqrt(to_tgt.x * to_tgt.x + to_tgt.z * to_tgt.z)
				if thlen > 0.6 then
					target_yaw = math.atan2(-to_tgt.x, to_tgt.z)
					target_pitch = math.max(-0.35, math.min(1.00, math.atan2(to_tgt.y, thlen)))
				else
					local hlen = math.sqrt(aim_d.x * aim_d.x + aim_d.z * aim_d.z)
					local raw_pitch = (hlen > 0.0001) and math.atan2(aim_d.y, hlen) or (-(gunner:get_look_vertical() or 0))
					target_pitch = math.max(-0.35, math.min(1.00, raw_pitch))
				end
			else
				local hlen = math.sqrt(aim_d.x * aim_d.x + aim_d.z * aim_d.z)
				local raw_pitch = (hlen > 0.0001) and math.atan2(aim_d.y, hlen) or (-(gunner:get_look_vertical() or 0))
				target_pitch = math.max(-0.35, math.min(1.00, raw_pitch))
			end
		else
			local hlen = math.sqrt(aim_d.x * aim_d.x + aim_d.z * aim_d.z)
			local raw_pitch = (hlen > 0.0001) and math.atan2(aim_d.y, hlen) or (-(gunner:get_look_vertical() or 0))
			target_pitch = math.max(-0.35, math.min(1.00, raw_pitch))
		end
	elseif driver and driver:is_player() then
		has_aim_actor = true
		target_yaw = driver:get_look_horizontal() or hull_yaw
		target_pitch = math.max(-0.35, math.min(1.00, -(driver:get_look_vertical() or 0)))
	end

	local tdiff = ((target_yaw - tyaw + math.pi) % (2 * math.pi)) - math.pi
	local max_tturn = (has_aim_actor and 32.0 or 8.0) * dtime
	if math.abs(tdiff) <= max_tturn then
		tyaw = target_yaw
	elseif tdiff > 0 then
		tyaw = tyaw + max_tturn
	else
		tyaw = tyaw - max_tturn
	end

	local pblend = math.min(1, (has_aim_actor and 28.0 or 8.0) * dtime)
	pitch = pitch + (target_pitch - pitch) * pblend

	veh.turret_yaw = tyaw
	veh.gun_pitch = pitch

	local rel_yaw = ((tyaw - hull_yaw + math.pi) % (2 * math.pi)) - math.pi
	if math.abs(rel_yaw - (veh.last_sent_turret or -999)) > 0.015 then
		local prev_t = veh.last_sent_turret or rel_yaw
		local wrap_safe_interp = (math.abs(rel_yaw - prev_t) < 1.5) and 0.05 or 0
		veh.last_sent_turret = rel_yaw
		veh.object:set_bone_override("turret", {
			rotation = {
				vec = vector.new(0, -rel_yaw, 0),
				absolute = true,
				interpolation = wrap_safe_interp,
			},
		})
	end
	if math.abs(pitch - (veh.last_sent_pitch or -999)) > 0.015 then
		veh.last_sent_pitch = pitch
		veh.object:set_bone_override("gun", {
			rotation = {
				vec = vector.new(-pitch, 0, 0),
				absolute = true,
				interpolation = 0.05,
			},
		})
	end
end

-- Inventory & World Tamper Locks while inside Stryker
local orig_node_dig = core.node_dig
function core.node_dig(pos, node, digger)
	if digger and digger:is_player() and stryker.active_crew[digger:get_player_name()] then
		return
	end
	return orig_node_dig(pos, node, digger)
end

local orig_item_place = core.item_place
function core.item_place(itemstack, placer, pointed_thing, param2)
	if placer and placer:is_player() and stryker.active_crew[placer:get_player_name()] then
		return itemstack, nil
	end
	return orig_item_place(itemstack, placer, pointed_thing, param2)
end

local orig_item_place_node = core.item_place_node
function core.item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
	if placer and placer:is_player() and stryker.active_crew[placer:get_player_name()] then
		return itemstack, nil
	end
	return orig_item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
end

local orig_item_drop = core.item_drop
function core.item_drop(itemstack, dropper, pos)
	if dropper and dropper:is_player() and stryker.active_crew[dropper:get_player_name()] then
		return itemstack
	end
	return orig_item_drop(itemstack, dropper, pos)
end

core.register_allow_player_inventory_action(function(player)
	if player and player:is_player() and stryker.active_crew[player:get_player_name()] then
		return 0
	end
end)

-- Register Main Stryker 8x8 Vehicle Entity
core.register_entity("stryker:vehicle", {
	initial_properties = {
		physical = true,
		collide_with_objects = true,
		hp_max = stryker.MAX_HP,
		visual = "mesh",
		mesh = "stryker.glb",
		textures = {"stryker_hull.png"},
		backface_culling = false,
		visual_size = {x = 10, y = 10, z = 10},
		collisionbox = DEFAULT_CBOX,
		selectionbox = {-1.7, 0.0, -3.2, 1.7, 2.75, 3.3},
		stepheight = 1.65,
	},

	hp = stryker.MAX_HP,
	fuel = stryker.MAX_FUEL,
	bullets = stryker.MAX_BULLETS,
	grenades = stryker.MAX_GRENADES,
	driver_name = "",
	gunner_name = "",
	passengers = nil,
	driver_chase_cam = false,
	gunner_chase_cam = false,
	gunner_scope_active = false,
	gunner_weapon = "mg",
	turret_yaw = nil,
	gun_pitch = 0,
	wheel_roll_rad = 0,
	wheel_steer_rad = 0,
	mg_cd = 0,
	gl_cd = 0,
	hud_timer = 0,
	aim_hud_timer = 0,
	engine_timer = 0,
	fuel_warn_cd = 0,
	water_warn_cd = 0,
	flooded = false,
	tree_sound_cd = 0,
	menu_touch_cd = 0,
	prev_ctrls = nil,
	last_wield_idxs = nil,
	passenger_chase = nil,
	passenger_chase_frac = nil,

	on_activate = function(self, staticdata)
		self.object:set_acceleration({x = 0, y = -14.0, z = 0})
		self.object:set_armor_groups({fleshy = 45})
		self.passengers = {}
		self.prev_ctrls = {}
		self.last_wield_idxs = {}
		self.passenger_chase = {}
		self.passenger_chase_frac = {}
		apply_veh_cbox(self, DEFAULT_CBOX)
		if staticdata and staticdata ~= "" then
			local data = core.deserialize(staticdata)
			if type(data) == "table" then
				self.hp = data.hp or stryker.MAX_HP
				self.fuel = data.fuel or stryker.MAX_FUEL
				self.bullets = data.bullets or stryker.MAX_BULLETS
				self.grenades = data.grenades or stryker.MAX_GRENADES
				self.gl_mode = (data.gl_mode == "smoke") and "smoke" or "hedp"
			end
		end
		self.object:set_hp(self.hp)
		self.turret_yaw = self.object:get_yaw() or 0
		self.gun_pitch = 0
		if self.object.set_animation then
			self.object:set_animation({x = 0, y = 1}, 1, 0, true)
		end
	end,

	get_staticdata = function(self)
		return core.serialize({
			hp = self.hp,
			fuel = self.fuel,
			bullets = self.bullets,
			grenades = self.grenades,
			gl_mode = self.gl_mode,
		})
	end,

	on_deactivate = function(self)
		eject_all_crew(self)
	end,

	on_rightclick = function(self, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		local cname = clicker:get_player_name()
		local role = stryker.get_actor_role(self, clicker)

		if role == "gunner" then
			if self.gunner_weapon == "gl" then
				stryker.fire_gl(self, clicker)
			else
				stryker.fire_mg(self, clicker)
			end
			return
		elseif role ~= nil then
			-- Driver and Passengers do not fire weapons
			return
		end

		-- Outside player holding military_fuel refuels directly on right-click!
		local wielded = clicker:get_wielded_item()
		local wname = wielded:get_name()
		if military_fuel.is_fuel_item(wname) then
			if self.fuel < stryker.MAX_FUEL then
				local val = military_fuel.get_fuel_value(wname)
				self.fuel = math.min(stryker.MAX_FUEL, self.fuel + val)
				wielded:take_item()
				clicker:set_wielded_item(wielded)
				stryker.play_sound("stryker_reload", self.object:get_pos(), 0.8, 20)
				local pct = math.floor((self.fuel / stryker.MAX_FUEL) * 100 + 0.5)
				core.chat_send_player(cname, S("Stryker refueled! Fuel: @1%", pct))
			else
				core.chat_send_player(cname, S("Fuel tank is already full."))
			end
			return
		end

		-- Automatic Hierarchy: Driver -> Gunner -> Passenger (1..9)
		if self.driver_name == "" then
			mount_player_role(self, clicker, "driver")
		elseif self.gunner_name == "" then
			mount_player_role(self, clicker, "gunner")
		else
			local ok, msg = mount_player_role(self, clicker, "passenger")
			if not ok and msg then
				core.chat_send_player(cname, S("Stryker is full (driver, gunner, and 9 passenger seats occupied)."))
			end
		end
	end,

	on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir, damage)
		if puncher and puncher:is_player() then
			local pname = puncher:get_player_name()
			local wielded = puncher:get_wielded_item()
			local wname = wielded:get_name()

			if puncher:get_player_control().sneak then
				local has_any = (self.driver_name ~= "") or (self.gunner_name ~= "")
				if not has_any and self.passengers then
					for i = 1, stryker.MAX_PASSENGERS do
						if self.passengers[i] then
							has_any = true
							break
						end
					end
				end
				if has_any then
					core.chat_send_player(pname, S("Cannot pick up the Stryker while crew or passengers are inside."))
					return true
				end

				local pos = self.object:get_pos()
				if pos and core.is_protected(pos, pname) then
					core.chat_send_player(pname, S("Area is protected."))
					return true
				end

				local item = ItemStack("stryker:vehicle")
				local meta = item:get_meta()
				meta:set_string("hp", tostring(math.floor(self.hp)))
				meta:set_string("fuel", tostring(math.floor(self.fuel * 10) / 10))
				meta:set_string("bullets", tostring(self.bullets))
				meta:set_string("grenades", tostring(self.grenades))
				meta:set_string("description", stryker.build_vehicle_description(
					self.hp, self.fuel, self.bullets, self.grenades))

				local inv = puncher:get_inventory()
				if inv:room_for_item("main", item) then
					inv:add_item("main", item)
				elseif pos then
					core.add_item(pos, item)
				end

				stryker.play_sound("stryker_reload", pos or puncher:get_pos(), 0.8, 20)
				core.chat_send_player(pname, S("Stryker 8x8 IFV picked up into inventory."))
				self.object:remove()
				return true
			end

			if military_fuel.is_fuel_item(wname) then
				if self.fuel < stryker.MAX_FUEL then
					local val = military_fuel.get_fuel_value(wname)
					self.fuel = math.min(stryker.MAX_FUEL, self.fuel + val)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					stryker.play_sound("stryker_reload", self.object:get_pos(), 0.8, 20)
					local pct = math.floor((self.fuel / stryker.MAX_FUEL) * 100 + 0.5)
					core.chat_send_player(pname, S("Stryker refueled! Fuel: @1%", pct))
				else
					core.chat_send_player(pname, S("Fuel tank is already full."))
				end
				return true
			elseif wname == "stryker:ammo_box" then
				if self.bullets < stryker.MAX_BULLETS then
					self.bullets = math.min(stryker.MAX_BULLETS, self.bullets + 100)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					stryker.play_sound("stryker_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("Bullets reloaded! .50 Cal: @1/@2", self.bullets, stryker.MAX_BULLETS))
				else
					core.chat_send_player(pname, S("Bullet magazine is already full."))
				end
				return true
			elseif wname == "stryker:grenade_box" then
				if self.grenades < stryker.MAX_GRENADES then
					self.grenades = math.min(stryker.MAX_GRENADES, self.grenades + 8)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					stryker.play_sound("stryker_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("40mm grenades loaded! Grenades: @1/@2", self.grenades, stryker.MAX_GRENADES))
				else
					core.chat_send_player(pname, S("40mm grenade hopper is already full."))
				end
				return true
			end
		end

		local dmg = damage or 0
		if dmg > 0 then
			self.hp = self.hp - math.max(1, math.floor(dmg * 0.65))
			self.object:set_hp(math.max(1, self.hp))
			if self.hp <= 0 then
				local pos = self.object:get_pos()
				eject_all_crew(self)
				if pos then
					stryker.explode(pos, puncher, self.object, 4.2, 7.5, 65)
				end
				self.object:remove()
			end
		end
		return true
	end,

	on_step = function(self, dtime)
		self.mg_cd = math.max(0, (self.mg_cd or 0) - dtime)
		self.gl_cd = math.max(0, (self.gl_cd or 0) - dtime)
		self.fuel_warn_cd = math.max(0, (self.fuel_warn_cd or 0) - dtime)
		self.water_warn_cd = math.max(0, (self.water_warn_cd or 0) - dtime)
		self.tree_sound_cd = math.max(0, (self.tree_sound_cd or 0) - dtime)
		self.menu_touch_cd = math.max(0, (self.menu_touch_cd or 0) - dtime)

		local pos = self.object:get_pos()
		if not pos then
			return
		end

		local in_water, water_below, flooded = check_vehicle_water(pos)
		local prev_flooded = (self.flooded == true)
		self.flooded = flooded
		self.tree_touch_timer = (self.tree_touch_timer or 0.08) + dtime

		-- 1) Validate all attached crew members (driver, gunner, passengers 1..9)
		local driver = nil
		if self.driver_name ~= "" then
			driver = core.get_player_by_name(self.driver_name)
			if not driver or not driver:is_player() or driver:get_attach() ~= self.object then
				eject_player_by_name(self, self.driver_name, false)
				driver = nil
			end
		end

		local gunner = nil
		if self.gunner_name ~= "" then
			gunner = core.get_player_by_name(self.gunner_name)
			if not gunner or not gunner:is_player() or gunner:get_attach() ~= self.object then
				eject_player_by_name(self, self.gunner_name, false)
				gunner = nil
			end
		end

		local active_passengers = {}
		if self.passengers then
			for i = 1, stryker.MAX_PASSENGERS do
				local pn = self.passengers[i]
				if pn then
					local pobj = core.get_player_by_name(pn)
					if not pobj or not pobj:is_player() or pobj:get_attach() ~= self.object then
						eject_player_by_name(self, pn, false)
					else
						table.insert(active_passengers, {idx = i, name = pn, player = pobj})
					end
				end
			end
		end

		-- 2) Process Non-Driving Crew Controls (Gunner & Passengers)
		if gunner then
			local gname = self.gunner_name
			local gctrl = gunner:get_player_control()
			local gprev = self.prev_ctrls[gname] or {}
			if gctrl.sneak and not gprev.sneak then
				eject_player_by_name(self, gname, true)
				gunner = nil
			else
				if gctrl.aux1 and not gprev.aux1 then
					stryker.show_control_panel(self, gunner)
				end
				if gctrl.zoom and not gprev.zoom then
					stryker.toggle_scope(self, gunner)
				end
				if gctrl.jump and not gprev.jump then
					stryker.toggle_camera_mode(self, gunner)
				end
				local gwidx = gunner:get_wield_index()
				if gwidx ~= self.last_wield_idxs[gname] then
					self.last_wield_idxs[gname] = gwidx
					if gwidx == 2 then
						stryker.toggle_scope(self, gunner)
					elseif gwidx == 3 then
						stryker.toggle_weapon(self, gunner)
					elseif gwidx == 4 then
						stryker.toggle_camera_mode(self, gunner)
					elseif gwidx == 5 then
						self.menu_touch_cd = 0.35
						stryker.show_control_panel(self, gunner)
					end
				end
				if gctrl.LMB or gctrl.RMB then
					if gwidx == 5 then
						local fresh_tap = (gctrl.LMB and not gprev.LMB) or (gctrl.RMB and not gprev.RMB)
						if fresh_tap and self.menu_touch_cd <= 0 then
							self.menu_touch_cd = 0.35
							stryker.show_control_panel(self, gunner)
						end
					elseif self.gunner_weapon == "gl" then
						stryker.fire_gl(self, gunner)
					else
						stryker.fire_mg(self, gunner)
					end
				end
				if gunner.is_player and gunner:is_player() then
					if self.gunner_chase_cam and not self.gunner_scope_active then
						local tf = compute_chase_target_frac(self, stryker.BONE_POS.seat_gunner, gunner:get_look_horizontal() or 0)
						local cf = self.gunner_chase_frac or 1.0
						self.gunner_chase_frac = cf + (tf - cf) * math.min(1, (tf < cf and 18 or 6) * dtime)
						local nb = stryker.get_chase_offsets(self, "gunner", gname)
						local _, nu = stryker.get_chase_offsets(self, "gunner", gname)
						if math.abs(nb - (self.gunner_last_cam_back or -999)) > 0.14 then
							self.gunner_last_cam_back = nb
							gunner:set_eye_offset({x = 0, y = nu * 10, z = -nb * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
						end
					end
					enforce_mineclonia_camera_state(self, gunner)
					self.prev_ctrls[gname] = {
						sneak = gctrl.sneak, jump = gctrl.jump, aux1 = gctrl.aux1,
						zoom = gctrl.zoom, LMB = gctrl.LMB, RMB = gctrl.RMB,
					}
				end
			end
		end

		for _, pinfo in ipairs(active_passengers) do
			local pn = pinfo.name
			local pobj = pinfo.player
			local pctrl = pobj:get_player_control()
			local pprev = self.prev_ctrls[pn] or {}
			if pctrl.sneak and not pprev.sneak then
				eject_player_by_name(self, pn, true)
			else
				if pctrl.aux1 and not pprev.aux1 then
					stryker.show_control_panel(self, pobj)
				end
				local pwidx = pobj:get_wield_index()
				if pwidx ~= self.last_wield_idxs[pn] then
					self.last_wield_idxs[pn] = pwidx
					if pwidx == 1 then
						self.menu_touch_cd = 0.35
						stryker.show_control_panel(self, pobj)
					elseif pwidx == 2 then
						eject_player_by_name(self, pn, true)
					end
				end
				if pwidx == 1 and (pctrl.LMB or pctrl.RMB) then
					local fresh = (pctrl.LMB and not pprev.LMB) or (pctrl.RMB and not pprev.RMB)
					if fresh and self.menu_touch_cd <= 0 then
						self.menu_touch_cd = 0.35
						stryker.show_control_panel(self, pobj)
					end
				elseif pwidx == 2 and ((pctrl.LMB and not pprev.LMB) or (pctrl.RMB and not pprev.RMB)) then
					eject_player_by_name(self, pn, true)
				end
				if pobj:get_attach() == self.object then
					local tf = compute_chase_target_frac(self, stryker.BONE_POS.passengers[pinfo.idx], pobj:get_look_horizontal() or 0)
					local cf = self.passenger_chase_frac[pn] or 1.0
					self.passenger_chase_frac[pn] = cf + (tf - cf) * math.min(1, (tf < cf and 18 or 6) * dtime)
					local nb, nu = stryker.get_chase_offsets(self, "passenger", pn)
					self.passenger_last_back = self.passenger_last_back or {}
					if math.abs(nb - (self.passenger_last_back[pn] or -999)) > 0.14 then
						self.passenger_last_back[pn] = nb
						pobj:set_eye_offset({x = 0, y = nu * 10, z = -nb * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
					end
					enforce_mineclonia_camera_state(self, pobj)
					self.prev_ctrls[pn] = {
						sneak = pctrl.sneak, jump = pctrl.jump, aux1 = pctrl.aux1,
						zoom = pctrl.zoom, LMB = pctrl.LMB, RMB = pctrl.RMB,
					}
				end
			end
		end

		-- 3) Driving & Hull Physics (STRICTLY Driver ONLY!)
		local yaw = self.object:get_yaw() or 0
		local fwd = core.yaw_to_dir(yaw)
		local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local vy = water_below and math.min(cur_vel.y, -2.5) or cur_vel.y
		local steer_rad = 0
		local moving = false

		if not driver then
			update_veh_collisionbox(self, pos, yaw, yaw, nil)
			if math.abs(vy) > 1.0 or self.tree_touch_timer >= 0.12 then
				self.tree_touch_timer = 0
				crush_trees_on_contact(self, pos, yaw, nil, self.last_driver_name or "", HULL_FRONT_3P, vy, false, false)
			end
			self.object:set_velocity({x = cur_vel.x * 0.82, y = vy, z = cur_vel.z * 0.82})
		else
			local dname = self.driver_name
			local dctrl = driver:get_player_control()
			local dprev = self.prev_ctrls[dname] or {}

			if dctrl.sneak and not dprev.sneak then
				eject_player_by_name(self, dname, true)
				driver = nil
			else
				if dctrl.aux1 and not dprev.aux1 then
					stryker.show_control_panel(self, driver)
				end
				if dctrl.jump and not dprev.jump then
					stryker.toggle_camera_mode(self, driver)
				end

				local dwidx = driver:get_wield_index()
				if dwidx ~= self.last_wield_idxs[dname] then
					self.last_wield_idxs[dname] = dwidx
					if dwidx == 1 then
						stryker.toggle_camera_mode(self, driver)
					elseif dwidx == 2 then
						self.menu_touch_cd = 0.35
						stryker.show_control_panel(self, driver)
					end
				end
				if dwidx == 2 and (dctrl.LMB or dctrl.RMB) then
					local fresh = (dctrl.LMB and not dprev.LMB) or (dctrl.RMB and not dprev.RMB)
					if fresh and self.menu_touch_cd <= 0 then
						self.menu_touch_cd = 0.35
						stryker.show_control_panel(self, driver)
					end
				end

				local phys = driver:get_physics_override()
				local base_speed = 4.0 * ((phys and phys.speed) or 1.0)
				local drive_speed = base_speed * 3.15
				if in_water then
					drive_speed = drive_speed * 0.42
				end

				local aim_yaw = driver:get_look_horizontal() or yaw
				if self.flooded then
					if not prev_flooded then
						stryker.play_sound("stryker_click", pos, 0.9, 24)
						self.water_warn_cd = 4.0
						core.chat_send_player(dname, core.colorize("#FF453A", S("Engine flooded! Stryker stopped in deep water.")))
						stryker.update_hud(self, driver)
						if gunner then stryker.update_hud(self, gunner) end
					end
				else
					local angle_diff = ((aim_yaw - yaw + math.pi) % (2 * math.pi)) - math.pi
					steer_rad = math.max(-0.48, math.min(0.48, angle_diff * 1.4))
					local max_turn = (in_water and 5.2 or 11.0) * dtime
					if math.abs(angle_diff) <= max_turn then
						yaw = aim_yaw
					elseif angle_diff > 0 then
						yaw = yaw + max_turn
					else
						yaw = yaw - max_turn
					end
					self.object:set_yaw(yaw)
					fwd = core.yaw_to_dir(yaw)
				end

				local safe_front = update_veh_collisionbox(self, pos, yaw, aim_yaw, driver)
				update_driver_1p_camera(self, pos, driver, aim_yaw, dtime, safe_front)

				local fwd_input = (dctrl.up and 1 or 0) - (dctrl.down and 1 or 0)
				local strafe_input = (dctrl.right and 1 or 0) - (dctrl.left and 1 or 0)
				local aim_dir = core.yaw_to_dir(aim_yaw)
				local aim_right = {x = aim_dir.z, y = 0, z = -aim_dir.x}
				local move_vec = {
					x = aim_dir.x * fwd_input + aim_right.x * strafe_input,
					y = 0,
					z = aim_dir.z * fwd_input + aim_right.z * strafe_input,
				}
				local move_len = math.sqrt(move_vec.x * move_vec.x + move_vec.z * move_vec.z)
				local hor_speed = math.sqrt(cur_vel.x * cur_vel.x + cur_vel.z * cur_vel.z)
				local on_tree = has_tree_under_veh(pos, yaw, dname, safe_front)

				if self.flooded then
					self.move_time = 0
					local brake = math.max(0, 1 - 12.0 * dtime)
					local bx, bz = cur_vel.x * brake, cur_vel.z * brake
					if math.abs(bx) < 0.08 then bx = 0 end
					if math.abs(bz) < 0.08 then bz = 0 end
					self.object:set_velocity({x = bx, y = vy, z = bz})
					if move_len > 0 and self.water_warn_cd <= 0 then
						self.water_warn_cd = 4.0
						core.chat_send_player(dname, core.colorize("#FF453A", S("Engine flooded! You cannot drive the Stryker in deep water.")))
					end
				elseif move_len > 0 then
					self.move_time = (self.move_time or 0) + dtime
					if self.fuel > 0 then
						local move_dir = {x = move_vec.x / move_len, y = 0, z = move_vec.z / move_len}
						local snow_blocked = (self.move_time >= 0.14) and (hor_speed < drive_speed * 0.45)
						crush_trees_on_contact(self, pos, yaw, move_dir, dname, safe_front, vy, on_tree, snow_blocked)

						local speed_mult = 1.0
						if fwd_input < 0 and strafe_input == 0 then
							speed_mult = 0.80
						elseif fwd_input == 0 and strafe_input ~= 0 then
							speed_mult = 0.88
						end

						local step_dist = drive_speed * speed_mult * math.max(dtime, 0.05)
						if is_1p_camera_blocked(self, pos, driver, move_dir, step_dist) then
							self.object:set_velocity({x = 0, y = vy, z = 0})
						else
							moving = true
							local target_vx = move_dir.x * drive_speed * speed_mult
							local target_vz = move_dir.z * drive_speed * speed_mult
							local blend = math.min(1, 11.5 * dtime)
							self.object:set_velocity({
								x = cur_vel.x + (target_vx - cur_vel.x) * blend,
								y = vy,
								z = cur_vel.z + (target_vz - cur_vel.z) * blend,
							})
							self.fuel = math.max(0, self.fuel - (0.38 * dtime))
						end
					else
						if math.abs(vy) > 1.0 or on_tree or (self.tree_touch_timer or 0) >= 0.08 then
							self.tree_touch_timer = 0
							crush_trees_on_contact(self, pos, yaw, nil, dname, safe_front, vy, on_tree, false)
						end
						self.object:set_velocity({x = 0, y = vy, z = 0})
						if self.fuel_warn_cd <= 0 then
							self.fuel_warn_cd = 4.0
							core.chat_send_player(dname, S("Out of fuel! Refuel the Stryker with military_fuel."))
						end
					end
				else
					self.move_time = 0
					local vel_dir = (hor_speed > 0.35) and {x = cur_vel.x / hor_speed, y = 0, z = cur_vel.z / hor_speed} or nil
					if vel_dir or math.abs(vy) > 1.0 or on_tree or (self.tree_touch_timer or 0) >= 0.08 then
						self.tree_touch_timer = 0
						crush_trees_on_contact(self, pos, yaw, vel_dir, dname, safe_front, vy, on_tree, false)
					end
					local brake = math.max(0, 1 - 10.0 * dtime)
					self.object:set_velocity({x = cur_vel.x * brake, y = vy, z = cur_vel.z * brake})
				end

				if self.driver_chase_cam then
					local tf = compute_chase_target_frac(self, stryker.BONE_POS.seat_driver, aim_yaw)
					local cf = self.driver_chase_frac or 1.0
					self.driver_chase_frac = cf + (tf - cf) * math.min(1, (tf < cf and 18 or 6) * dtime)
					local nb, nu = stryker.get_chase_offsets(self, "driver", dname)
					if math.abs(nb - (self.driver_last_cam_back or -999)) > 0.14 then
						self.driver_last_cam_back = nb
						driver:set_eye_offset({x = 0, y = nu * 10, z = -nb * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
					end
				end

				enforce_mineclonia_camera_state(self, driver)
				self.prev_ctrls[dname] = {
					sneak = dctrl.sneak, jump = dctrl.jump, aux1 = dctrl.aux1,
					zoom = dctrl.zoom, LMB = dctrl.LMB, RMB = dctrl.RMB,
				}
			end
		end

		-- 4) Update Skeletal Bone Animations (8 Wheels roll + 4 Front Steer + RWS Turret 360 + Gun Pitch)
		local new_vel = self.object:get_velocity() or cur_vel
		local signed_fwd_speed = new_vel.x * fwd.x + new_vel.z * fwd.z
		update_skeletal_animations(self, dtime, yaw, signed_fwd_speed, steer_rad)

		-- 5) Engine Rumble & Exhaust Particles
		self.engine_timer = (self.engine_timer or 0) + dtime
		if moving and not self.flooded and self.engine_timer >= 0.80 then
			self.engine_timer = 0
			stryker.play_sound("stryker_engine", pos, 0.35, 28)
			local right = {x = fwd.z, y = 0, z = -fwd.x}
			core.add_particle({
				pos = {x = pos.x + right.x * 1.15 + fwd.x * 1.0, y = pos.y + 2.05, z = pos.z + right.z * 1.15 + fwd.z * 1.0},
				velocity = {x = right.x * 0.9, y = 1.6, z = right.z * 0.9},
				expirationtime = 0.65,
				size = 2.6,
				texture = "stryker_smoke_particle.png",
			})
		end

		-- 6) Refresh HUDs smoothly for all occupants
		if gunner then
			self.aim_hud_timer = (self.aim_hud_timer or 0) + dtime
			if stryker.is_3p_aim(self, gunner) and self.aim_hud_timer >= 0.05 then
				self.aim_hud_timer = 0
				stryker.update_3p_aim_hud(self, gunner)
			end
		end
		self.hud_timer = (self.hud_timer or 0) + dtime
		if self.hud_timer >= 0.15 then
			self.hud_timer = 0
			if driver then stryker.update_hud(self, driver) end
			if gunner then stryker.update_hud(self, gunner) end
			for _, pinfo in ipairs(active_passengers) do
				stryker.update_hud(self, pinfo.player)
			end
		end
	end,
})

-- Server-Verified Role-Restricted Control Panel Formspec Actions
core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= "stryker:panel" then
		return false
	end
	local pname = player:get_player_name()
	local veh = stryker.active_crew[pname]
	if not veh or not veh.object or not veh.object:get_pos() then
		return true
	end
	local role = stryker.get_actor_role(veh, player)
	if not role then
		return true
	end

	if fields.btn_exit then
		core.close_formspec(pname, "stryker:panel")
		eject_player_by_name(veh, pname, true)
		return true
	elseif fields.btn_close or fields.quit then
		core.close_formspec(pname, "stryker:panel")
		return true
	elseif fields.btn_cam then
		if role ~= "passenger" then
			stryker.toggle_camera_mode(veh, player)
			stryker.show_control_panel(veh, player)
		end
		return true
	end

	if role == "driver" then
		if fields.btn_refuel then
			try_refuel_from_inv(veh, player)
			stryker.update_hud(veh, player)
			stryker.show_control_panel(veh, player)
		end
	elseif role == "gunner" then
		if fields.btn_scope then
			stryker.toggle_scope(veh, player)
			stryker.show_control_panel(veh, player)
		elseif fields.btn_weapon then
			stryker.toggle_weapon(veh, player)
			stryker.show_control_panel(veh, player)
		elseif fields.btn_gl_mode then
			stryker.toggle_grenade_mode(veh, player)
			stryker.show_control_panel(veh, player)
		elseif fields.btn_bullets then
			try_rearm_bullets_from_inv(veh, player)
			stryker.update_hud(veh, player)
			stryker.show_control_panel(veh, player)
		elseif fields.btn_grenades then
			try_rearm_grenades_from_inv(veh, player)
			stryker.update_hud(veh, player)
			stryker.show_control_panel(veh, player)
		elseif fields.btn_refuel then
			core.chat_send_player(pname, S("Gunner cannot refuel the Stryker."))
		end
	end
	return true
end)

-- Full Armored Immunity for All Crew & Passengers Inside Closed Stryker Hull
core.register_on_player_hpchange(function(player, hp_change)
	if hp_change < 0 and stryker.is_player_protected(player) then
		return 0, true
	end
	return hp_change
end, true)

core.register_on_leaveplayer(function(player)
	local pname = player:get_player_name()
	local veh = stryker.active_crew[pname]
	if veh then
		eject_player_by_name(veh, pname, false)
	end
end)

core.register_on_dieplayer(function(player)
	local pname = player:get_player_name()
	local veh = stryker.active_crew[pname]
	if veh then
		eject_player_by_name(veh, pname, true)
	else
		restore_vehicle_hotbar(player)
		restore_player_appearance(player)
	end
end)

core.register_on_joinplayer(function(player)
	local meta = player:get_meta()
	if meta:get_string("stryker_in_veh") == "1"
			or meta:get_string("stryker_saved_hotbar") ~= ""
			or meta:get_string("stryker_orig_vsize") ~= ""
			or meta:get_string("stryker_orig_nametag") ~= "" then
		cleanup_player_view(player)
	else
		restore_vehicle_hotbar(player)
	end
end)

-- Watchdog cleanup if player detaches unexpectedly
local watchdog_timer = 0
core.register_globalstep(function(dtime)
	watchdog_timer = watchdog_timer + dtime
	if watchdog_timer < 0.5 then
		return
	end
	watchdog_timer = 0
	for pname, veh in pairs(stryker.active_crew) do
		local player = core.get_player_by_name(pname)
		local valid_veh = veh and veh.object and veh.object:get_pos() ~= nil
		local role = valid_veh and stryker.get_actor_role(veh, player) or nil
		if not player or not player:is_player() or not valid_veh or not role or player:get_attach() ~= veh.object then
			if player and player:is_player() then
				cleanup_player_view(player)
			else
				stryker.active_crew[pname] = nil
			end
			if veh then
				eject_player_by_name(veh, pname, false)
			end
		end
	end
end)

-- Chat Command: /stryker <driver|gunner|passenger [1-9]|exit>
core.register_chatcommand("stryker", {
	params = "<driver | gunner | passenger [1-9] | exit>",
	description = S("Enter a specific seat in a nearby Stryker 8x8 IFV (driver, gunner, passenger) or open menu."),
	func = function(name, param)
		local player = core.get_player_by_name(name)
		if not player then
			return false
		end
		local raw = (param or ""):match("^%s*(.-)%s*$"):lower()
		if raw == "" then
			local cur = stryker.active_crew[name]
			if cur and cur.object and cur.object:get_pos() then
				stryker.show_control_panel(cur, player)
				return true
			end
			return false, S("Usage: /stryker <driver | gunner | passenger [1-9] | exit>")
		end

		if raw == "exit" or raw == "salir" or raw == "leave" then
			local cur = stryker.active_crew[name]
			if not cur then
				return false, S("You are not inside a Stryker vehicle.")
			end
			eject_player_by_name(cur, name, true)
			return true, S("Exited Stryker vehicle.")
		end

		local arg1, arg2 = raw:match("^(%S+)%s*(%S*)$")
		local role
		if arg1 == "driver" or arg1 == "conductor" then
			role = "driver"
		elseif arg1 == "gunner" or arg1 == "artillero" or arg1 == "turret" then
			role = "gunner"
		elseif arg1 == "passenger" or arg1 == "pasajero" then
			role = "passenger"
		else
			return false, S("Unknown role '@1'. Use: /stryker driver | gunner | passenger", arg1)
		end

		local slot_num = (role == "passenger" and arg2 ~= "") and tonumber(arg2) or nil
		local target_veh = stryker.active_crew[name]
		if not target_veh or not target_veh.object or not target_veh.object:get_pos() then
			local ppos = player:get_pos()
			local best_dist = 8.5
			for _, obj in ipairs(core.get_objects_inside_radius(ppos, 8.5)) do
				local ent = obj:get_luaentity()
				if ent and ent.name == "stryker:vehicle" then
					local d = vector.distance(ppos, obj:get_pos())
					if d < best_dist then
						best_dist = d
						target_veh = ent
					end
				end
			end
		end

		if not target_veh then
			return false, S("No Stryker vehicle nearby (get within 8 blocks).")
		end

		local ok, msg = mount_player_role(target_veh, player, role, slot_num)
		return ok, msg
	end,
})

core.register_on_mods_loaded(function()
	if mcl_fovapi then
		for _, fn_name in ipairs({"apply_fov_effects", "update_fov", "apply_fov", "add_modifier", "remove_modifier"}) do
			local orig = mcl_fovapi[fn_name]
			if type(orig) == "function" then
				mcl_fovapi[fn_name] = function(player, ...)
					if player and player.is_player and player:is_player()
							and stryker.active_crew[player:get_player_name()] then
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
			if player and player.is_player and player:is_player()
					and stryker.active_crew[player:get_player_name()] then
				return orig_sprint(player, false, ...)
			end
			return orig_sprint(player, sprinting, ...)
		end
	end
end)
