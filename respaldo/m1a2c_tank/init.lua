-- m1a2c_tank/init.lua
-- Main M1A2C Tank entity, driving physics (3x player speed), seats, immunity, and controls

local S = core.get_translator("m1a2c_tank")
local modpath = core.get_modpath("m1a2c_tank")

m1a2c_tank = m1a2c_tank or {}
m1a2c_tank.MAX_HP = 600
m1a2c_tank.MAX_FUEL = 100
m1a2c_tank.MAX_BULLETS = 500
m1a2c_tank.MAX_SHELLS = 40
m1a2c_tank.RETICLE_Y_3P = 0.37
m1a2c_tank.RETICLE_Y_TOP_MG = 0.28
m1a2c_tank.CHASE_FOV_MULT = 1.18
m1a2c_tank.TOP_MG_FOV_MULT = 1.38
-- Posicion del personaje y rotacion de brazos en la torreta (SOLO Supavoxel / Mineclonia / MineClone2; NO modifica Minetest Game)
m1a2c_tank.TOP_MG_POS_MCL = {x = 0, y = 20, z = -3}
m1a2c_tank.TOP_MG_ROT_MCL = {x = 0, y = 0, z = 0}
m1a2c_tank.TOP_MG_ARM_RIGHT_MCL = {x = 70, y = 5.5, z = 0}
m1a2c_tank.TOP_MG_ARM_LEFT_MCL = {x = 85, y = -4, z = 0}
m1a2c_tank.active_drivers = {}

dofile(modpath .. "/compat.lua")
dofile(modpath .. "/weapons.lua")
dofile(modpath .. "/hud.lua")
dofile(modpath .. "/crafts.lua")

local CONTROL_ITEMS = {
	"m1a2c_tank:btn_fire",
	"m1a2c_tank:btn_scope",
	"m1a2c_tank:btn_weapon",
	"m1a2c_tank:btn_seat",
	"m1a2c_tank:btn_menu",
}

local CHASE_BACK = 5.0
local CHASE_UP = 3.8
local CHASE_MIN_FRAC = 0.42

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
		wield_image = "m1a2c_blank.png",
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

register_hud_button_item("m1a2c_tank:btn_fire", S("Tank Fire Mode"), "m1a2c_btn_fire.png")
register_hud_button_item("m1a2c_tank:btn_scope", S("Toggle Telescopic Sight"), "m1a2c_btn_scope.png")
register_hud_button_item("m1a2c_tank:btn_weapon", S("Switch: Cannon / Coaxial MG"), "m1a2c_btn_weapon.png")
register_hud_button_item("m1a2c_tank:btn_seat", S("Climb to Top Machine Gun"), "m1a2c_btn_seat.png")
register_hud_button_item("m1a2c_tank:btn_menu", S("Tank Control & Resupply Menu"), "m1a2c_btn_menu.png", function(player)
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers[pname]
	if tank and (tank.menu_touch_cd or 0) <= 0 then
		tank.menu_touch_cd = 0.35
		m1a2c_tank.show_control_panel(tank, player)
	end
end)
register_hud_button_item("m1a2c_tank:slot_lock", "", "m1a2c_blank.png")

local function equip_tank_hotbar(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local inv = player:get_inventory()
	local hotbar_cap = math.min(inv:get_size("main") or 8, 10)
	if meta:get_string("m1a2c_saved_hotbar") == "" then
		local saved = {}
		for i = 1, hotbar_cap do
			saved[i] = inv:get_stack("main", i):to_string()
		end
		meta:set_string("m1a2c_saved_hotbar", core.serialize(saved))
	end
	for i = 1, hotbar_cap do
		if i <= #CONTROL_ITEMS then
			inv:set_stack("main", i, ItemStack(CONTROL_ITEMS[i]))
		else
			inv:set_stack("main", i, ItemStack("m1a2c_tank:slot_lock"))
		end
	end
end

local function restore_tank_hotbar(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw = meta:get_string("m1a2c_saved_hotbar")
	local inv = player:get_inventory()
	if raw ~= "" then
		local saved = core.deserialize(raw)
		if type(saved) == "table" then
			local hotbar_cap = math.min(inv:get_size("main") or 8, 10)
			for i = 1, hotbar_cap do
				local st = ItemStack(saved[i] or "")
				local sname = st:get_name()
				if sname:sub(1, 15) == "m1a2c_tank:btn_" or sname == "m1a2c_tank:slot_lock" then
					st = ItemStack("")
				end
				inv:set_stack("main", i, st)
			end
		end
		meta:set_string("m1a2c_saved_hotbar", "")
	else
		-- Safety cleanup in case any control button lingered
		local size = inv:get_size("main") or 32
		for i = 1, size do
			local st = inv:get_stack("main", i)
			if not st:is_empty() then
				local sname = st:get_name()
				if sname:sub(1, 15) == "m1a2c_tank:btn_" or sname == "m1a2c_tank:slot_lock" then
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
	local raw = meta:get_string("m1a2c_orig_vsize")
	local vs = {x = 1, y = 1, z = 1}

	if raw ~= "" then
		local parsed = core.deserialize(raw)
		vs = sanitize_visual_size(parsed)
		meta:set_string("m1a2c_orig_vsize", "")
	end
	player:set_properties({visual_size = vs})
end

local function get_chase_offsets(tank)
	local frac = (tank and tank.chase_frac) or 1.0
	local back = CHASE_BACK * frac
	local up = 3.0 + (CHASE_UP - 3.0) * frac
	return back, up
end

local function compute_chase_target_frac(pos, look_yaw)
	local ray_origin = {x = pos.x, y = pos.y + 3.2, z = pos.z}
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

local function hide_mcl_wield_entity(player)
	if not player or not player:is_player() or not m1a2c_tank.is_mcl_or_supavoxel() then
		return
	end
	if player.set_bone_override then
		player:set_bone_override("Wield_Item", {
			scale = {vec = vector.new(0, 0, 0), absolute = true},
		})
	end
end

-- Exact world-space 1st-person camera eye origin matching apply_seat_transform
function m1a2c_tank.get_camera_eye_pos(tank, driver)
	local tpos = tank.object:get_pos()
	local tprops = tank.object:get_properties()
	local tankSize = (tprops and tprops.visual_size) or {x = 15, y = 15, z = 15}
	local tank_yaw = tank.object:get_yaw() or 0
	local look_yaw = driver:get_look_horizontal() or tank_yaw
	local tank_fwd = core.yaw_to_dir(tank_yaw)
	local look_horiz = core.yaw_to_dir(look_yaw)
	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47

	if tank.seat_mode == "top_mg" then
		local mp = m1a2c_tank.is_mcl_or_supavoxel() and m1a2c_tank.TOP_MG_POS_MCL or {x = 0, y = 20, z = -3}
		local base_x = tpos.x + tank_fwd.x * (mp.z * 0.1)
		local base_y = tpos.y + (mp.y * 0.1) + eye_h
		local base_z = tpos.z + tank_fwd.z * (mp.z * 0.1)
		if tank.scope_active then
			-- 1st-person telescopic sight above top .50 cal MG
			return {
				x = base_x + look_horiz.x * 2.3,
				y = base_y + 2.3,
				z = base_z + look_horiz.z * 2.3,
			}
		else
			-- Native 3rd-person camera at engine max offset ({0, 15, -5} + 4.0 boom behind player)
			local look_dir = driver:get_look_dir()
			return {
				x = base_x - look_horiz.x * 0.5 - look_dir.x * 4.0,
				y = math.max(tpos.y + 1.0, base_y + 1.5 - look_dir.y * 4.0),
				z = base_z - look_horiz.z * 0.5 - look_dir.z * 4.0,
			}
		end
	elseif tank.chase_cam then
		if tank.scope_active then
			-- Front telescopic sight mounted ahead of the turret (attach y=8 -> +0.8, eye_offset {0, 8, 56})
			return {
				x = tpos.x + look_horiz.x * 5.6,
				y = tpos.y + 0.8 + eye_h + 0.8,
				z = tpos.z + look_horiz.z * 5.6,
			}
		else
			-- Rear chase camera offset from tank center along look direction (attach y=8 -> +0.8)
			local back, up = get_chase_offsets(tank)
			return {
				x = tpos.x - look_horiz.x * back,
				y = tpos.y + 0.8 + eye_h + up,
				z = tpos.z - look_horiz.z * back,
			}
		end
	else
		-- Default Front Screen: attach {0, 8, 0} (+0.8y) and eye_offset {0, 4, 55} (+0.4y, +5.5z)
		return {
			x = tpos.x + look_horiz.x * 5.5,
			y = tpos.y + 0.8 + eye_h + 0.4,
			z = tpos.z + look_horiz.z * 5.5,
		}
	end
end

local function apply_fov(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	if tank.scope_active then
		player:set_fov(0.32, true, 0.12)
	elseif tank.seat_mode == "top_mg" then
		-- Wide-angle multiplier pushes native 3rd-person camera back to max view
		player:set_fov(m1a2c_tank.TOP_MG_FOV_MULT or 1.38, true, 0.15)
	elseif tank.seat_mode == "inside" and tank.chase_cam then
		player:set_fov(m1a2c_tank.CHASE_FOV_MULT, true, 0.15)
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
	local tprops = tank.object:get_properties()
	local tankSize = (tprops and tprops.visual_size) or {x = 15, y = 15, z = 15}

	if tank.seat_mode == "inside" then
		if not preserve_attach or player:get_attach() ~= tank.object then
			player:set_attach(tank.object, "", {x = 0, y = 8, z = 0}, {x = 0, y = 0, z = 0}, false)
		end
		if tank.chase_cam then
			if tank.scope_active then
				-- Front telescopic sight position when in chase mode
				player:set_eye_offset({x = 0, y = 8, z = 56}, {x = 0, y = 26, z = -140}, {x = 0, y = 26, z = 120})
			else
				-- Far rear chase camera using unclamped firstperson eye_offset (orbits cleanly around tank)
				local back, up = get_chase_offsets(tank)
				tank.last_cam_back = back
				player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
			end
		else
			-- Character is invisible inside the tank; 1st-person camera sits cleanly ahead behind the HUD screen
			player:set_eye_offset({x = 0, y = 4, z = 55}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 100})
		end
		player:set_properties({visual_size = {x = 0, y = 0, z = 0}})
		player:hud_set_flags({
			hotbar = true,
			wielditem = false,
			crosshair = false,
		})
		if player.set_bone_override then
			player:set_bone_override("Arm_Right", nil)
			player:set_bone_override("Arm_Left", nil)
			if m1a2c_tank.is_mcl_or_supavoxel() then
				player:set_bone_override("Wield_Item", nil)
			end
		end
		if m1a2c_tank.is_mcl_or_supavoxel() and mcl_player and mcl_player.player_attached then
			mcl_player.player_attached[player:get_player_name()] = true
		end
	else
		-- Top turret position behind the .50 cal MG: character stays visible & fixed while FOV + offset pull 3P back
		local meta = player:get_meta()
		local raw = meta:get_string("m1a2c_orig_vsize")
		local vs = sanitize_visual_size(raw ~= "" and core.deserialize(raw) or nil)
		meta:set_string("m1a2c_orig_vsize", core.serialize(vs))
		player:hud_set_flags({
			hotbar = true,
			wielditem = false,
			crosshair = false,
		})

		if m1a2c_tank.is_mcl_or_supavoxel() then
			-- Posicion del personaje y brazos en la torreta EXCLUSIVA para Supavoxel, Mineclonia y MineClone2 (Minetest Game intacto)
			local pname = player:get_player_name()
			if mcl_player and mcl_player.player_attached then
				mcl_player.player_attached[pname] = true
				if mcl_player.player_set_animation then
					mcl_player.player_set_animation(player, "stand", 0)
				end
			end
			local mp = m1a2c_tank.TOP_MG_POS_MCL
			local mr = m1a2c_tank.TOP_MG_ROT_MCL
			player:set_attach(tank.object, "", {x = mp.x / tankSize.x, y = mp.y / tankSize.y, z = mp.z / tankSize.z}, mr, true)
			player:set_properties({visual_size = {x = vs.x / tankSize.x, y = vs.y / tankSize.y, z = vs.z / tankSize.z}})
			player:set_eye_offset({x = 0, y = 23, z = 23}, {x = 0, y = 50, z = -220}, {x = 0, y = 18, z = 120})
			if player.set_bone_override then
				local ar = m1a2c_tank.TOP_MG_ARM_RIGHT_MCL
				local al = m1a2c_tank.TOP_MG_ARM_LEFT_MCL
				player:set_bone_override("Arm_Right", {
					rotation = {
						vec = vector.new(math.rad(ar.x), math.rad(ar.y), math.rad(ar.z)),
						absolute = true,
					},
				})
				player:set_bone_override("Arm_Left", {
					rotation = {
						vec = vector.new(math.rad(al.x), math.rad(al.y), math.rad(al.z)),
						absolute = true,
					},
				})
			end
			hide_mcl_wield_entity(player)
		else
			-- Minetest Game (sin cambios)
			player:set_attach(tank.object, "", {x = 0, y = 20 / tankSize.y, z = -3 / tankSize.z}, {x = 0, y = 0, z = 0}, true)
			player:set_properties({visual_size = {x = vs.x / tankSize.x, y = vs.y / tankSize.y, z = vs.z / tankSize.z}})
			player:set_eye_offset({x = 0, y = 23, z = 23}, {x = 0, y = 50, z = -220}, {x = 0, y = 18, z = 120})

			-- En versiones modernas (Minetest 5.9 / Luanti):
			if player.set_bone_override then
				local rotacion_brazos = {
					vec = vector.new(math.rad(-100), math.rad(-5), 0),
					absolute = true,
				}
				player:set_bone_override("Arm_Right", {rotation = rotacion_brazos})
				player:set_bone_override("Arm_Left", {
					rotation = {
						vec = vector.new(math.rad(-100), math.rad(5), 0),
						absolute = true,
					},
				})
			end
		end
	end
end

local function apply_scope(tank, player, enabled)
	tank.scope_active = enabled
	if player and player:is_player() then
		if tank.seat_mode == "inside" and tank.chase_cam then
			apply_seat_transform(tank, player, true)
		end
		apply_fov(tank, player)
	end
end

local function mount_driver(tank, player)
	local pname = player:get_player_name()
	if m1a2c_tank.active_drivers[pname] then
		return
	end

	tank.driver_name = pname
	tank.seat_mode = "inside"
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
	local existing = meta:get_string("m1a2c_orig_vsize")
	local parsed_existing = (existing ~= "" and core.deserialize(existing)) or nil
	if not parsed_existing or (parsed_existing.x or 0) <= 0.05 or (parsed_existing.y or 0) <= 0.05 then
		local props = player:get_properties()
		local vs = sanitize_visual_size(props and props.visual_size)
		meta:set_string("m1a2c_orig_vsize", core.serialize(vs))
	end

	m1a2c_tank.active_drivers[pname] = tank
	meta:set_string("m1a2c_in_tank", "1")
	equip_tank_hotbar(player)
	apply_seat_transform(tank, player)
	apply_fov(tank, player)
	m1a2c_tank.update_hud(tank, player)
	m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.7, 20)
end

local function cleanup_player_tank_view(player)
	if not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	m1a2c_tank.active_drivers[pname] = nil
	if player:get_attach() then
		player:set_detach()
	end
	restore_player_visual_size(player)
	player:set_eye_offset({x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0})
	player:set_fov(0, false, 0)
	player:hud_set_flags({
		wielditem = true,
		crosshair = true,
	})
	if player.set_bone_override then
		player:set_bone_override("Arm_Right", nil)
		player:set_bone_override("Arm_Left", nil)
		if m1a2c_tank.is_mcl_or_supavoxel() then
			player:set_bone_override("Wield_Item", nil)
		end
	end
	if mcl_player and mcl_player.player_attached then
		mcl_player.player_attached[pname] = nil
	end
	restore_tank_hotbar(player)
	player:get_meta():set_string("m1a2c_in_tank", "")
	m1a2c_tank.remove_hud(player)
	core.close_formspec(pname, "m1a2c_tank:panel")
end

function m1a2c_tank.eject_driver(tank, player)
	if not tank then
		return
	end
	local pname = tank.driver_name
	local drv = player or (pname and pname ~= "" and core.get_player_by_name(pname)) or nil

	if pname and pname ~= "" then
		m1a2c_tank.active_drivers[pname] = nil
	end
	tank.driver_name = ""
	tank.scope_active = false
	tank.seat_mode = "inside"

	if drv and drv:is_player() then
		cleanup_player_tank_view(drv)

		local tpos = tank.object and tank.object:get_pos()
		if tpos then
			local yaw = tank.object:get_yaw() or 0
			local side_x = math.cos(yaw) * 3.2
			local side_z = math.sin(yaw) * 3.2
			drv:set_pos({x = tpos.x + side_x, y = tpos.y + 0.6, z = tpos.z + side_z})
		end
	end
end

function m1a2c_tank.toggle_seat(tank, player)
	if not tank or not player then
		return
	end
	tank.scope_active = false
	if tank.seat_mode == "inside" then
		tank.seat_mode = "top_mg"
		core.chat_send_player(player:get_player_name(),
			S("Top turret position: You can only fire the top machine gun and are exposed to damage!"))
	else
		tank.seat_mode = "inside"
		core.chat_send_player(player:get_player_name(),
			S("Returned inside armored hull: Protected from damage."))
	end
	apply_seat_transform(tank, player)
	apply_fov(tank, player)
	m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.7, 20)
	m1a2c_tank.update_hud(tank, player)
end

function m1a2c_tank.toggle_weapon(tank, player)
	if not tank or not player or tank.seat_mode ~= "inside" then
		return
	end
	tank.active_weapon = (tank.active_weapon == "cannon") and "coaxial" or "cannon"
	m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.8, 16)
	m1a2c_tank.update_hud(tank, player)
end

function m1a2c_tank.toggle_scope(tank, player)
	if not tank or not player then
		return
	end
	apply_scope(tank, player, not tank.scope_active)
	m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.8, 16)
	m1a2c_tank.update_hud(tank, player)
end

function m1a2c_tank.toggle_camera_mode(tank, player)
	if not tank or not player or tank.seat_mode ~= "inside" then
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
	m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.8, 16)
	m1a2c_tank.update_hud(tank, player)
end

-- Helper to consume an item from visible main inventory OR the saved hotbar (temporarily hidden while driving)
local function take_item_including_saved_hotbar(player, itemname)
	local inv = player:get_inventory()
	local stack = ItemStack(itemname .. " 1")
	if inv:contains_item("main", stack) then
		inv:remove_item("main", stack)
		return true
	end

	local meta = player:get_meta()
	local raw = meta:get_string("m1a2c_saved_hotbar")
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
						meta:set_string("m1a2c_saved_hotbar", core.serialize(saved))
						return true
					end
				end
			end
		end
	end
	return false
end

-- Helper to refuel/rearm from player inventory (either via panel or punch)
local function try_refuel_from_inv(tank, player)
	if tank.fuel >= m1a2c_tank.MAX_FUEL then
		core.chat_send_player(player:get_player_name(), S("Fuel tank is already full."))
		return false
	end
	for itemname, val in pairs(military_fuel.registered_fuels) do
		if take_item_including_saved_hotbar(player, itemname) then
			tank.fuel = math.min(m1a2c_tank.MAX_FUEL, tank.fuel + val)
			m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.8, 20)
			local pct = math.floor((tank.fuel / m1a2c_tank.MAX_FUEL) * 100 + 0.5)
			core.chat_send_player(player:get_player_name(), S("Tank refueled! Fuel: @1%", pct))
			return true
		end
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function try_rearm_bullets_from_inv(tank, player)
	if tank.bullets >= m1a2c_tank.MAX_BULLETS then
		core.chat_send_player(player:get_player_name(), S("Bullet magazine is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "m1a2c_tank:ammo_box") then
		tank.bullets = math.min(m1a2c_tank.MAX_BULLETS, tank.bullets + 100)
		m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(),
			S("Bullets reloaded! Bullets: @1/@2", tank.bullets, m1a2c_tank.MAX_BULLETS))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function try_rearm_shells_from_inv(tank, player)
	if tank.shells >= m1a2c_tank.MAX_SHELLS then
		core.chat_send_player(player:get_player_name(), S("Shell rack is already full."))
		return false
	end
	if take_item_including_saved_hotbar(player, "m1a2c_tank:tank_shell") then
		tank.shells = math.min(m1a2c_tank.MAX_SHELLS, tank.shells + 4)
		m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.8, 20)
		core.chat_send_player(player:get_player_name(),
			S("Shells loaded! Shells: @1/@2", tank.shells, m1a2c_tank.MAX_SHELLS))
		return true
	end
	core.chat_send_player(player:get_player_name(), S("No compatible item in your inventory."))
	return false
end

local function fire_active_weapon(self_tank, shooter)
	if self_tank.seat_mode == "top_mg" then
		m1a2c_tank.fire_machine_gun(self_tank, shooter, "top")
	elseif self_tank.active_weapon == "cannon" then
		m1a2c_tank.fire_cannon(self_tank, shooter)
	else
		m1a2c_tank.fire_machine_gun(self_tank, shooter, "coaxial")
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

local function check_tank_water(pos)
	local p_mid = {x = pos.x, y = pos.y + 0.6, z = pos.z}
	local p_low = {x = pos.x, y = pos.y + 0.1, z = pos.z}
	local p_under = {x = pos.x, y = pos.y - 0.35, z = pos.z}
	local in_water = is_water_node(core.get_node(p_mid).name)
		or is_water_node(core.get_node(p_low).name)
	local water_below = is_water_node(core.get_node(p_under).name)
	return in_water or water_below, water_below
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
		or (def.groups.log or 0) > 0
		or (def.groups.sapling or 0) > 0
end

local function crush_trees_on_contact(tank, pos, yaw, move_dir, pname)
	local fwd = (move_dir and math.sqrt(move_dir.x * move_dir.x + move_dir.z * move_dir.z) > 0.01)
		and {x = move_dir.x, y = 0, z = move_dir.z}
		or core.yaw_to_dir(yaw)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local crushed = false
	local seen = {}

	for f = -1.0, 3.3, 0.9 do
		for s = -2.2, 2.2, 0.9 do
			for dy = 0, 3 do
				local wx = math.floor(pos.x + fwd.x * f + right.x * s + 0.5)
				local wy = math.floor(pos.y + dy + 0.5)
				local wz = math.floor(pos.z + fwd.z * f + right.z * s + 0.5)
				local key = wx .. "," .. wy .. "," .. wz
				if not seen[key] then
					seen[key] = true
					local np = {x = wx, y = wy, z = wz}
					local node = core.get_node_or_nil(np)
					if node and is_tree_node(node.name) then
						if not pname or pname == "" or not core.is_protected(np, pname) then
							local drops = core.get_node_drops(node.name, "")
							core.remove_node(np)
							crushed = true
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
								texture = "m1a2c_smoke_particle.png",
							})
						end
					end
				end
			end
		end
	end

	if crushed and (tank.tree_sound_cd or 0) <= 0 then
		tank.tree_sound_cd = 0.25
		m1a2c_tank.play_sound("m1a2c_reload", pos, 0.65, 24)
	end
end

-- Prevent breaking blocks, placing objects, dropping items, or altering inventory while operating the tank
local orig_node_dig = core.node_dig
function core.node_dig(pos, node, digger)
	if digger and digger:is_player() and m1a2c_tank.active_drivers[digger:get_player_name()] then
		return
	end
	return orig_node_dig(pos, node, digger)
end

local orig_item_place = core.item_place
function core.item_place(itemstack, placer, pointed_thing, param2)
	if placer and placer:is_player() and m1a2c_tank.active_drivers[placer:get_player_name()] then
		return itemstack, nil
	end
	return orig_item_place(itemstack, placer, pointed_thing, param2)
end

local orig_item_place_node = core.item_place_node
function core.item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
	if placer and placer:is_player() and m1a2c_tank.active_drivers[placer:get_player_name()] then
		return itemstack, nil
	end
	return orig_item_place_node(itemstack, placer, pointed_thing, param2, prevent_after_place)
end

local orig_item_drop = core.item_drop
function core.item_drop(itemstack, dropper, pos)
	if dropper and dropper:is_player() and m1a2c_tank.active_drivers[dropper:get_player_name()] then
		return itemstack
	end
	return orig_item_drop(itemstack, dropper, pos)
end

core.register_allow_player_inventory_action(function(player, action, inventory, inventory_info)
	if player and player:is_player() and m1a2c_tank.active_drivers[player:get_player_name()] then
		return 0
	end
end)

-- Main M1A2C Tank Entity
core.register_entity("m1a2c_tank:tank", {
	initial_properties = {
		physical = true,
		collide_with_objects = true,
		hp_max = m1a2c_tank.MAX_HP,
		visual = "mesh",
		mesh = "m1a2c_tank.obj",
		textures = {"m1a2c_tank_desert.png"},
		backface_culling = false,
		visual_size = {x = 15, y = 15, z = 15},
		collisionbox = {-1.75, 0.0, -1.75, 1.75, 2.75, 1.75},
		selectionbox = {-2.2, 0.0, -2.2, 2.2, 3.2, 2.2},
		stepheight = 1.55,
	},

	hp = m1a2c_tank.MAX_HP,
	fuel = m1a2c_tank.MAX_FUEL,
	bullets = m1a2c_tank.MAX_BULLETS,
	shells = m1a2c_tank.MAX_SHELLS,
	driver_name = "",
	seat_mode = "inside",
	active_weapon = "cannon",
	scope_active = false,
	cannon_cd = 0,
	mg_cd = 0,
	hud_timer = 0,
	aim_hud_timer = 0,
	engine_timer = 0,
	fuel_warn_cd = 0,
	tree_sound_cd = 0,
	prev_ctrl = nil,

	on_activate = function(self, staticdata)
		self.object:set_acceleration({x = 0, y = -14.0, z = 0})
		self.object:set_armor_groups({fleshy = 35})
		if staticdata and staticdata ~= "" then
			local data = core.deserialize(staticdata)
			if type(data) == "table" then
				self.hp = data.hp or m1a2c_tank.MAX_HP
				self.fuel = data.fuel or m1a2c_tank.MAX_FUEL
				self.bullets = data.bullets or m1a2c_tank.MAX_BULLETS
				self.shells = data.shells or m1a2c_tank.MAX_SHELLS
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
			m1a2c_tank.eject_driver(self)
		end
	end,

	on_rightclick = function(self, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		local cname = clicker:get_player_name()
		if self.driver_name == "" then
			mount_driver(self, clicker)
		elseif self.driver_name == cname then
			-- Tapping/holding screen while inside ONLY fires (never opens menu)
			fire_active_weapon(self, clicker)
		else
			core.chat_send_player(cname, S("Tank is occupied by another player."))
		end
	end,

	on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir, damage)
		if puncher and puncher:is_player() then
			local pname = puncher:get_player_name()
			local wielded = puncher:get_wielded_item()
			local wname = wielded:get_name()

			-- Easy pick up / removal: hold Sneak + touch/punch the M1A2C Tank
			if puncher:get_player_control().sneak then
				if self.driver_name ~= "" then
					core.chat_send_player(pname, S("Cannot pick up a tank while someone is inside."))
					return true
				end
				local pos = self.object:get_pos()
				if pos and core.is_protected(pos, pname) then
					core.chat_send_player(pname, S("Area is protected."))
					return true
				end

				local item = ItemStack("m1a2c_tank:tank")
				local meta = item:get_meta()
				meta:set_string("hp", tostring(math.floor(self.hp)))
				meta:set_string("fuel", tostring(math.floor(self.fuel * 10) / 10))
				meta:set_string("bullets", tostring(self.bullets))
				meta:set_string("shells", tostring(self.shells))
				meta:set_string("description", m1a2c_tank.build_tank_description(
					self.hp, self.fuel, self.bullets, self.shells))

				local inv = puncher:get_inventory()
				if inv:room_for_item("main", item) then
					inv:add_item("main", item)
				elseif pos then
					core.add_item(pos, item)
				end

				m1a2c_tank.play_sound("m1a2c_reload", pos or puncher:get_pos(), 0.8, 20)
				core.chat_send_player(pname, S("M1A2C Tank picked up into inventory."))
				self.object:remove()
				return true
			end

			-- Direct refueling / rearming by punching tank with fuel, ammo box, or shell
			if military_fuel.is_fuel_item(wname) then
				if self.fuel < m1a2c_tank.MAX_FUEL then
					local val = military_fuel.get_fuel_value(wname)
					self.fuel = math.min(m1a2c_tank.MAX_FUEL, self.fuel + val)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					m1a2c_tank.play_sound("m1a2c_reload", self.object:get_pos(), 0.8, 20)
					local pct = math.floor((self.fuel / m1a2c_tank.MAX_FUEL) * 100 + 0.5)
					core.chat_send_player(pname, S("Tank refueled! Fuel: @1%", pct))
				else
					core.chat_send_player(pname, S("Fuel tank is already full."))
				end
				return true
			elseif wname == "m1a2c_tank:ammo_box" then
				if self.bullets < m1a2c_tank.MAX_BULLETS then
					self.bullets = math.min(m1a2c_tank.MAX_BULLETS, self.bullets + 100)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					m1a2c_tank.play_sound("m1a2c_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("Bullets reloaded! Bullets: @1/@2", self.bullets, m1a2c_tank.MAX_BULLETS))
				else
					core.chat_send_player(pname, S("Bullet magazine is already full."))
				end
				return true
			elseif wname == "m1a2c_tank:tank_shell" then
				if self.shells < m1a2c_tank.MAX_SHELLS then
					self.shells = math.min(m1a2c_tank.MAX_SHELLS, self.shells + 4)
					wielded:take_item()
					puncher:set_wielded_item(wielded)
					m1a2c_tank.play_sound("m1a2c_reload", self.object:get_pos(), 0.8, 20)
					core.chat_send_player(pname, S("Shells loaded! Shells: @1/@2", self.shells, m1a2c_tank.MAX_SHELLS))
				else
					core.chat_send_player(pname, S("Shell rack is already full."))
				end
				return true
			end
		end

		-- Heavy armored damage handling (very high HP, hard to destroy)
		local dmg = damage or 0
		if dmg > 0 then
			self.hp = self.hp - math.max(1, math.floor(dmg * 0.5))
			self.object:set_hp(math.max(1, self.hp))
			if self.hp <= 0 then
				local pos = self.object:get_pos()
				m1a2c_tank.eject_driver(self)
				if pos then
					m1a2c_tank.explode(pos, puncher, self.object)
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
		self.tree_sound_cd = math.max(0, (self.tree_sound_cd or 0) - dtime)
		self.menu_touch_cd = math.max(0, (self.menu_touch_cd or 0) - dtime)

		local pos = self.object:get_pos()
		if not pos then
			return
		end

		local in_water, water_below = check_tank_water(pos)

		if self.driver_name == "" then
			local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
			local vy = water_below and math.min(cur_vel.y, -2.6) or cur_vel.y
			self.object:set_velocity({x = cur_vel.x * 0.8, y = vy, z = cur_vel.z * 0.8})
			return
		end

		local driver = core.get_player_by_name(self.driver_name)
		if not driver or not driver:is_player() or driver:get_attach() ~= self.object then
			m1a2c_tank.eject_driver(self, driver)
			return
		end

		local ctrl = driver:get_player_control()
		local prev = self.prev_ctrl or {}

		-- Exit tank with Sneak
		if ctrl.sneak and not prev.sneak then
			m1a2c_tank.eject_driver(self, driver)
			return
		end

		-- Toggle Seat (Inside <-> Top Machine Gun) with Jump / Space
		if ctrl.jump and not prev.jump then
			m1a2c_tank.toggle_seat(self, driver)
		end

		-- Open M1A2C Tank Menu via dedicated Aux1 / E button
		if ctrl.aux1 and not prev.aux1 then
			m1a2c_tank.show_control_panel(self, driver)
		end

		-- Toggle Telescopic Sight with Zoom / Z
		if ctrl.zoom and not prev.zoom then
			m1a2c_tank.toggle_scope(self, driver)
		end

		-- Direct clickable HUD Hotbar Buttons (Slots 2..5 execute actions immediately!)
		local widx = driver:get_wield_index()
		if widx ~= self.last_wield_idx then
			self.last_wield_idx = widx
			if widx == 2 then
				m1a2c_tank.toggle_scope(self, driver)
			elseif widx == 3 and self.seat_mode == "inside" then
				m1a2c_tank.toggle_weapon(self, driver)
			elseif widx == 4 then
				m1a2c_tank.toggle_seat(self, driver)
			elseif widx == 5 then
				self.menu_touch_cd = 0.35
				m1a2c_tank.show_control_panel(self, driver)
			end
		end

		-- Pressing or holding the screen fires active weapon, OR re-opens menu when existing slot [5] button is touched
		if ctrl.LMB or ctrl.RMB then
			if widx == 5 then
				local fresh_tap = (ctrl.LMB and not prev.LMB) or (ctrl.RMB and not prev.RMB)
				if fresh_tap and self.menu_touch_cd <= 0 then
					self.menu_touch_cd = 0.35
					m1a2c_tank.show_control_panel(self, driver)
				end
			else
				if self.seat_mode == "top_mg" then
					m1a2c_tank.fire_machine_gun(self, driver, "top")
				elseif self.active_weapon == "cannon" then
					m1a2c_tank.fire_cannon(self, driver)
				else
					m1a2c_tank.fire_machine_gun(self, driver, "coaxial")
				end
			end
		end

		-- Improved Mobility: M1A2C Tank steers & moves toward where the character looks/aims
		local phys = driver:get_physics_override()
		local base_player_speed = 4.0 * ((phys and phys.speed) or 1.0)
		local tank_speed = base_player_speed * 3.0
		if in_water then
			tank_speed = tank_speed * 0.40
		end

		local yaw = self.object:get_yaw() or 0
		local aim_yaw = driver:get_look_horizontal() or yaw
		local angle_diff = ((aim_yaw - yaw + math.pi) % (2 * math.pi)) - math.pi
		local max_turn = (in_water and 5.0 or 10.5) * dtime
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

		local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local vy = water_below and math.min(cur_vel.y, -2.6) or cur_vel.y
		local moving = false

		if move_len > 0 then
			if self.fuel > 0 then
				moving = true
				local move_dir = {x = move_vec.x / move_len, y = 0, z = move_vec.z / move_len}
				-- Destroy trees on contact along movement direction
				crush_trees_on_contact(self, pos, yaw, move_dir, self.driver_name)

				local speed_mult = 1.0
				if fwd_input < 0 and strafe_input == 0 then
					speed_mult = 0.80
				elseif fwd_input == 0 and strafe_input ~= 0 then
					speed_mult = 0.88
				end

				local target_vx = move_dir.x * tank_speed * speed_mult
				local target_vz = move_dir.z * tank_speed * speed_mult
				local blend = math.min(1, 11.5 * dtime)
				local vx = cur_vel.x + (target_vx - cur_vel.x) * blend
				local vz = cur_vel.z + (target_vz - cur_vel.z) * blend
				self.object:set_velocity({x = vx, y = vy, z = vz})
				self.fuel = math.max(0, self.fuel - (0.45 * dtime))
			else
				self.object:set_velocity({x = 0, y = vy, z = 0})
				if self.fuel_warn_cd <= 0 then
					self.fuel_warn_cd = 4.0
					core.chat_send_player(self.driver_name, S("Out of fuel! Refuel the tank with military gasoline."))
				end
			end
		else
			local brake = math.max(0, 1 - 10.0 * dtime)
			self.object:set_velocity({x = cur_vel.x * brake, y = vy, z = cur_vel.z * brake})
		end

		-- Engine rumble & exhaust smoke while moving
		self.engine_timer = self.engine_timer + dtime
		if moving and self.engine_timer >= 0.85 then
			self.engine_timer = 0
			m1a2c_tank.play_sound("m1a2c_engine", pos, 0.35, 28)
			local back = core.yaw_to_dir(yaw + math.pi)
			core.add_particle({
				pos = {x = pos.x + back.x * 2.8, y = pos.y + 1.7, z = pos.z + back.z * 2.8},
				velocity = {x = back.x * 1.5, y = 1.8, z = back.z * 1.5},
				expirationtime = 0.7,
				size = 3.2,
				texture = "m1a2c_smoke_particle.png",
			})
		end

		-- Anti-collision raycast update ONLY when Far Chase camera mode is active
		if self.seat_mode == "inside" and self.chase_cam and not self.scope_active then
			local target_frac = compute_chase_target_frac(pos, aim_yaw)
			local cur_frac = self.chase_frac or 1.0
			local cam_blend = (target_frac < cur_frac) and math.min(1, 18.0 * dtime) or math.min(1, 6.0 * dtime)
			self.chase_frac = cur_frac + (target_frac - cur_frac) * cam_blend
			local new_back, new_up = get_chase_offsets(self)
			if math.abs(new_back - (self.last_cam_back or -999)) > 0.14 then
				self.last_cam_back = new_back
				driver:set_eye_offset({x = 0, y = new_up * 10, z = -new_back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
			end
		end

		if m1a2c_tank.is_3p_aim(self) then
			self.aim_hud_timer = (self.aim_hud_timer or 0) + dtime
			if self.aim_hud_timer >= 0.05 then
				self.aim_hud_timer = 0
				m1a2c_tank.update_3p_aim_hud(self, driver)
			end
		end

		-- Refresh HUD smoothly
		self.hud_timer = self.hud_timer + dtime
		if self.hud_timer >= 0.15 then
			self.hud_timer = 0
			m1a2c_tank.update_hud(self, driver)
			if self.seat_mode == "top_mg" then
				hide_mcl_wield_entity(driver)
			end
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
	if formname ~= "m1a2c_tank:panel" then
		return false
	end
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers[pname]
	if not tank or not tank.object or not tank.object:get_pos() then
		return true
	end

	if fields.btn_scope then
		m1a2c_tank.toggle_scope(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_weapon then
		m1a2c_tank.toggle_weapon(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_seat then
		m1a2c_tank.toggle_seat(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_cam then
		m1a2c_tank.toggle_camera_mode(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_refuel then
		try_refuel_from_inv(tank, player)
		m1a2c_tank.update_hud(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_bullets then
		try_rearm_bullets_from_inv(tank, player)
		m1a2c_tank.update_hud(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_shells then
		try_rearm_shells_from_inv(tank, player)
		m1a2c_tank.update_hud(tank, player)
		m1a2c_tank.show_control_panel(tank, player)
	elseif fields.btn_exit then
		core.close_formspec(pname, "m1a2c_tank:panel")
		m1a2c_tank.eject_driver(tank, player)
	end
	return true
end)

-- Armored Immunity Inside Tank vs. Exposed on Top MG
core.register_on_player_hpchange(function(player, hp_change, reason)
	if hp_change < 0 and m1a2c_tank.is_player_protected(player) then
		return 0, true
	end
	return hp_change
end, true)

-- Cleanup on disconnect or death (when exposed on top MG)
core.register_on_leaveplayer(function(player)
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers[pname]
	if tank then
		m1a2c_tank.eject_driver(tank, player)
	end
end)

core.register_on_dieplayer(function(player)
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers[pname]
	if tank then
		m1a2c_tank.eject_driver(tank, player)
	else
		restore_tank_hotbar(player)
	end
end)

core.register_on_joinplayer(function(player)
	local meta = player:get_meta()
	if meta:get_string("m1a2c_in_tank") == "1"
			or meta:get_string("m1a2c_saved_hotbar") ~= ""
			or meta:get_string("m1a2c_orig_vsize") ~= "" then
		cleanup_player_tank_view(player)
	else
		-- Safety cleanup only if stray tank button items remain, without touching camera/HUD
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
	for pname, tank in pairs(m1a2c_tank.active_drivers) do
		local player = core.get_player_by_name(pname)
		local valid_tank = tank and tank.object and tank.object:get_pos() ~= nil
		if not player or not player:is_player() or not valid_tank or player:get_attach() ~= tank.object then
			if player and player:is_player() then
				cleanup_player_tank_view(player)
			else
				m1a2c_tank.active_drivers[pname] = nil
			end
			if tank then
				tank.driver_name = ""
			end
		end
	end
end)

core.register_chatcommand("tank", {
	description = S("M1A2C Tank Control & Resupply Panel"),
	func = function(name)
		local player = core.get_player_by_name(name)
		local tank = m1a2c_tank.active_drivers[name]
		if player and tank then
			m1a2c_tank.show_control_panel(tank, player)
			return true
		end
		return false
	end,
})
