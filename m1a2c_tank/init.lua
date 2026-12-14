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
-- Reticula elevada en torreta EXCLUSIVA para Mineclonia (no afecta Minetest Game ni Supavoxel)
m1a2c_tank.RETICLE_Y_TOP_MG_MINECLONIA = 0.15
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
local CAM_1P_Z_DEFAULT = 6.60
local CAM_1P_Y_DEFAULT = 0.0
local CAM_1P_Y_SCOPE = 0.1
local HULL_HALF_W = 1.50
local HULL_BACK_Z = 1.85
local HULL_FRONT_3P = 2.05
local HULL_FRONT_1P = 7.05
local DEFAULT_CBOX = {-1.55, 0.0, -1.85, 1.55, 2.75, 2.05}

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

local function restore_player_local_animation(player)
	if not player or not player:is_player() then
		return
	end
	local meta = player:get_meta()
	local raw = meta:get_string("m1a2c_orig_local_anim")
	if raw ~= "" then
		local saved = core.deserialize(raw)
		meta:set_string("m1a2c_orig_local_anim", "")
		if type(saved) == "table" and saved.idle and saved.walk and saved.dig and saved.walk_dig then
			player:set_local_animation(saved.idle, saved.walk, saved.dig, saved.walk_dig, saved.speed or 30)
		end
	end
end

local function freeze_turret_player_pose(player)
	if not player or not player:is_player() then
		return
	end
	local still = {x = 0, y = 0}
	if player.get_local_animation and player.set_local_animation then
		local meta = player:get_meta()
		local idle, walk, dig, walk_dig, speed = player:get_local_animation()
		if meta:get_string("m1a2c_orig_local_anim") == "" then
			meta:set_string("m1a2c_orig_local_anim", core.serialize({
				idle = idle or {x = 0, y = 79},
				walk = walk or {x = 168, y = 187},
				dig = dig or {x = 189, y = 198},
				walk_dig = walk_dig or {x = 200, y = 219},
				speed = speed or 30,
			}))
		end
		local still_frame = (idle and idle.x) or 0
		still = {x = still_frame, y = still_frame}
		if not idle or idle.x ~= still.x or idle.y ~= still.y or (speed or 0) ~= 0 then
			player:set_local_animation(still, still, still, still, 0)
		end
	end
	if mcl_player and mcl_player.player_set_animation then
		mcl_player.player_set_animation(player, "stand", 0)
	end
	if player_api and player_api.set_animation then
		player_api.set_animation(player, "stand", 0)
	end
	if sv_player and sv_player.player_set_animation then
		sv_player.player_set_animation(player, "stand", 0)
	end
	if player.set_animation then
		player:set_animation(still, 0, 0, false)
	end
end

local function enforce_mineclonia_camera_state(tank, player)
	if not tank or not player or not player:is_player() or not m1a2c_tank.is_mineclonia() then
		return
	end
	set_mcl_player_attached(player, true)

	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	local scope_active = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active

	local want_fov, want_mult
	if scope_active then
		want_fov, want_mult = 0.32, true
	elseif seat_mode == "top_mg" then
		want_fov, want_mult = (m1a2c_tank.TOP_MG_FOV_MULT or 1.38), true
	elseif seat_mode == "inside" and tank.chase_cam then
		want_fov, want_mult = (m1a2c_tank.CHASE_FOV_MULT or 1.18), true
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

	if seat_mode == "top_mg" and player.get_eye_offset then
		local _, third = player:get_eye_offset()
		if not third or math.abs(third.y - 45) > 1 or math.abs(third.z - (-200)) > 1 then
			player:set_eye_offset({x = 0, y = 23, z = 23}, {x = 0, y = 45, z = -200}, {x = 0, y = 18, z = 120})
		end
	end

	if player.hud_get_flags then
		local flags = player:hud_get_flags()
		if flags and (flags.crosshair ~= false or flags.wielditem ~= false) then
			player:hud_set_flags({hotbar = true, wielditem = false, crosshair = false})
		end
	end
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

local TOP_MG_PIVOT_OBJ = {x = 0.0, y = 1.98, z = 0.18}

-- Exact world-space 1st-person camera eye origin matching apply_seat_transform
function m1a2c_tank.get_camera_eye_pos(tank, actor)
	local tpos = tank.object:get_pos()
	local tank_yaw = tank.object:get_yaw() or 0
	local top_mg_yaw = m1a2c_tank.get_top_mg_yaw and m1a2c_tank.get_top_mg_yaw(tank) or tank_yaw
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, actor) or tank.seat_mode
	local scope_active = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active
	local look_yaw = (actor and actor.is_player and actor:is_player()) and (actor:get_look_horizontal() or top_mg_yaw) or top_mg_yaw
	local mg_fwd = core.yaw_to_dir(top_mg_yaw)
	local mg_right = {x = mg_fwd.z, y = 0, z = -mg_fwd.x}
	local look_horiz = core.yaw_to_dir(look_yaw)
	local props = actor and actor:get_properties()
	local eye_h = (props and props.eye_height) or 1.47

	if seat_mode == "top_mg" then
		local mp = m1a2c_tank.is_mcl_or_supavoxel() and m1a2c_tank.TOP_MG_POS_MCL or {x = 0, y = 20, z = -3}
		local pivot = (m1a2c_tank.get_top_mg_pivot_world and m1a2c_tank.get_top_mg_pivot_world(tank)) or tpos
		local behind_pivot = (TOP_MG_PIVOT_OBJ.z - (mp.z / 15)) * 1.5
		local right_pivot = ((mp.x / 15) - TOP_MG_PIVOT_OBJ.x) * 1.5
		local base_x = pivot.x - mg_fwd.x * behind_pivot + mg_right.x * right_pivot
		local base_y = tpos.y + (mp.y * 0.1) + eye_h
		local base_z = pivot.z - mg_fwd.z * behind_pivot + mg_right.z * right_pivot
		if scope_active then
			-- 1st-person telescopic sight above top .50 cal MG
			return {
				x = base_x + look_horiz.x * 2.3,
				y = base_y + 2.3,
				z = base_z + look_horiz.z * 2.3,
			}
		else
			-- Native 3rd-person camera at engine max offset ({0, 15, -5} + 4.0 boom behind player)
			local look_dir = (actor and actor.is_player and actor:is_player()) and actor:get_look_dir() or mg_fwd
			return {
				x = base_x - look_horiz.x * 0.5 - look_dir.x * 4.0,
				y = math.max(tpos.y + 1.0, base_y + 1.5 - look_dir.y * 4.0),
				z = base_z - look_horiz.z * 0.5 - look_dir.z * 4.0,
			}
		end
	elseif tank.chase_cam then
		if scope_active then
			-- Front telescopic sight mounted inside the extended Z collisionbox and well ahead of barrel tip (6.60 > 5.55)
			local oz = tank.cam_1p_z or CAM_1P_Z_DEFAULT
			local oy = tank.cam_1p_y or CAM_1P_Y_SCOPE
			return {
				x = tpos.x + look_horiz.x * oz,
				y = tpos.y + 0.8 + eye_h + oy,
				z = tpos.z + look_horiz.z * oz,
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
		-- Default Front Screen: inside extended Z collisionbox (6.60 < 7.05) and well ahead of cannon & hull (5.55)
		local oz = tank.cam_1p_z or CAM_1P_Z_DEFAULT
		local oy = tank.cam_1p_y or CAM_1P_Y_DEFAULT
		return {
			x = tpos.x + look_horiz.x * oz,
			y = tpos.y + 0.8 + eye_h + oy,
			z = tpos.z + look_horiz.z * oz,
		}
	end
end

local function apply_fov(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	local scope_active = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active
	if scope_active then
		player:set_fov(0.32, true, 0.12)
	elseif seat_mode == "top_mg" then
		-- Wide-angle multiplier pushes native 3rd-person camera back to max view
		player:set_fov(m1a2c_tank.TOP_MG_FOV_MULT or 1.38, true, 0.15)
	elseif seat_mode == "inside" and tank.chase_cam then
		player:set_fov(m1a2c_tank.CHASE_FOV_MULT, true, 0.15)
	else
		player:set_fov(0, false, 0.12)
	end
end

local function ensure_top_mg(tank)
	if not tank or not tank.object then
		return nil
	end
	local pos = tank.object:get_pos()
	if not pos then
		return nil
	end
	if tank.top_mg_obj and tank.top_mg_obj:get_pos() then
		if tank.top_mg_obj:get_attach() ~= tank.object then
			local rel_deg = tank.last_top_mg_deg or 0
			tank.top_mg_obj:set_attach(tank.object, "", TOP_MG_PIVOT_OBJ, {x = 0, y = rel_deg, z = 0}, true)
		end
		return tank.top_mg_obj
	end
	local mobj = core.add_entity(pos, "m1a2c_tank:top_mg")
	if mobj then
		local ment = mobj:get_luaentity()
		if ment then
			ment.tank_obj = tank.object
		end
		tank.top_mg_obj = mobj
		tank.last_top_mg_deg = tank.last_top_mg_deg or 0
		mobj:set_attach(tank.object, "", TOP_MG_PIVOT_OBJ, {x = 0, y = tank.last_top_mg_deg, z = 0}, true)
	end
	return mobj
end

local function apply_top_mg_rotation(tank, target_rel_deg)
	local mobj = ensure_top_mg(tank)
	if not mobj then
		return
	end
	local last = tank.last_top_mg_deg or 0
	if math.abs(target_rel_deg - last) >= 0.7 or (target_rel_deg == 0 and last ~= 0) then
		tank.last_top_mg_deg = target_rel_deg
		mobj:set_attach(tank.object, "", TOP_MG_PIVOT_OBJ, {x = 0, y = target_rel_deg, z = 0}, true)
	end
end

local function apply_seat_transform(tank, actor, preserve_attach)
	if not tank or not actor then
		return
	end
	local is_player = actor.is_player and actor:is_player() or false
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, actor) or tank.seat_mode
	if not preserve_attach and actor:get_attach() then
		actor:set_detach()
	end
	if seat_mode == "inside" and is_player then
		local player = actor
		tank.cam_1p_z = nil
		tank.cam_1p_y = nil
		tank.last_1p_z = nil
		tank.last_1p_y = nil

		if not preserve_attach or player:get_attach() ~= tank.object then
			player:set_attach(tank.object, "", {x = 0, y = 8, z = 0}, {x = 0, y = 0, z = 0}, false)
		end
		if tank.chase_cam then
			if tank.scope_active then
				-- Front telescopic sight inside extended Z collisionbox (6.60 < 7.05, well ahead of 5.55 barrel)
				tank.cam_1p_z = CAM_1P_Z_DEFAULT
				tank.cam_1p_y = CAM_1P_Y_SCOPE
				tank.last_1p_z = CAM_1P_Z_DEFAULT
				tank.last_1p_y = CAM_1P_Y_SCOPE
				player:set_eye_offset({x = 0, y = CAM_1P_Y_SCOPE * 10, z = CAM_1P_Z_DEFAULT * 10}, {x = 0, y = 26, z = -140}, {x = 0, y = 26, z = 120})
			else
				-- Far rear chase camera using unclamped firstperson eye_offset (orbits cleanly around tank)
				local back, up = get_chase_offsets(tank)
				tank.last_cam_back = back
				player:set_eye_offset({x = 0, y = up * 10, z = -back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
			end
		else
			-- Character is invisible inside the tank; 1st-person camera sits well ahead of cannon & hull inside extended Z box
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
		if player.set_bone_override then
			player:set_bone_override("Arm_Right", nil)
			player:set_bone_override("Arm_Left", nil)
			if m1a2c_tank.is_mcl_or_supavoxel() then
				player:set_bone_override("Wield_Item", nil)
			end
		end
		set_mcl_player_attached(player, true)
		restore_player_local_animation(player)
	else
		-- Top roof .50 cal MG position (attached to top_mg_obj so 360 pintle swivel moves gunner too)
		local mg_obj = ensure_top_mg(tank)
		local attach_parent = mg_obj or tank.object
		local tprops = tank.object and tank.object:get_properties()
		local tankSize = (tprops and tprops.visual_size) or {x = 15, y = 15, z = 15}
		local piv = mg_obj and TOP_MG_PIVOT_OBJ or {x = 0, y = 0, z = 0}
		local vs = {x = 1, y = 1, z = 1}
		if is_player then
			local meta = actor:get_meta()
			local raw = meta:get_string("m1a2c_orig_vsize")
			vs = sanitize_visual_size(raw ~= "" and core.deserialize(raw) or nil)
			meta:set_string("m1a2c_orig_vsize", core.serialize(vs))
			actor:hud_set_flags({
				hotbar = true,
				wielditem = false,
				crosshair = false,
			})
			set_mcl_player_attached(actor, true)
		else
			local ent = actor:get_luaentity()
			if ent and ent.orig_visual_size then
				vs = sanitize_visual_size(ent.orig_visual_size)
			else
				vs = sanitize_visual_size(actor:get_properties() and actor:get_properties().visual_size)
				if ent then
					ent.orig_visual_size = vs
				end
			end
		end

		if m1a2c_tank.is_mcl_or_supavoxel() then
			local mp = m1a2c_tank.TOP_MG_POS_MCL
			local mr = m1a2c_tank.TOP_MG_ROT_MCL
			actor:set_attach(attach_parent, "", {
				x = (mp.x / tankSize.x) - piv.x,
				y = (mp.y / tankSize.y) - piv.y,
				z = (mp.z / tankSize.z) - piv.z,
			}, mr, true)
			actor:set_properties({visual_size = {x = vs.x / tankSize.x, y = vs.y / tankSize.y, z = vs.z / tankSize.z}})
			if is_player then
				actor:set_eye_offset({x = 0, y = 23, z = 23}, {x = 0, y = 45, z = -200}, {x = 0, y = 18, z = 120})
				freeze_turret_player_pose(actor)
				hide_mcl_wield_entity(actor)
			elseif actor.set_animation then
				actor:set_animation({x = 0, y = 0}, 0, 0, false)
			end
			if actor.set_bone_override then
				local ar = m1a2c_tank.TOP_MG_ARM_RIGHT_MCL
				local al = m1a2c_tank.TOP_MG_ARM_LEFT_MCL
				actor:set_bone_override("Arm_Right", {
					rotation = {
						vec = vector.new(math.rad(ar.x), math.rad(ar.y), math.rad(ar.z)),
						absolute = true,
					},
				})
				actor:set_bone_override("Arm_Left", {
					rotation = {
						vec = vector.new(math.rad(al.x), math.rad(al.y), math.rad(al.z)),
						absolute = true,
					},
				})
			end
		else
			actor:set_attach(attach_parent, "", {
				x = 0 - piv.x,
				y = (20 / tankSize.y) - piv.y,
				z = (-3 / tankSize.z) - piv.z,
			}, {x = 0, y = 0, z = 0}, true)
			actor:set_properties({visual_size = {x = vs.x / tankSize.x, y = vs.y / tankSize.y, z = vs.z / tankSize.z}})
			if is_player then
				actor:set_eye_offset({x = 0, y = 23, z = 23}, {x = 0, y = 45, z = -200}, {x = 0, y = 18, z = 120})
				freeze_turret_player_pose(actor)
			elseif actor.set_animation then
				actor:set_animation({x = 0, y = 0}, 0, 0, false)
			end
			if actor.set_bone_override then
				actor:set_bone_override("Arm_Right", {
					rotation = {
						vec = vector.new(math.rad(-100), math.rad(-5), 0),
						absolute = true,
					},
				})
				actor:set_bone_override("Arm_Left", {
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
	if not tank or not player or not player:is_player() then
		return
	end
	local seat_mode = m1a2c_tank.get_actor_seat_mode and m1a2c_tank.get_actor_seat_mode(tank, player) or tank.seat_mode
	if seat_mode == "top_mg" then
		tank.gunner_scope_active = enabled
	else
		tank.scope_active = enabled
		tank.cam_1p_z = nil
		tank.cam_1p_y = nil
		tank.last_1p_z = nil
		tank.last_1p_y = nil
		apply_seat_transform(tank, player, true)
	end
	apply_fov(tank, player)
end

function m1a2c_tank.has_gunner(tank)
	return tank ~= nil and tank.gunner_obj ~= nil and tank.gunner_obj:get_pos() ~= nil
end

local function sync_tank_legacy_seat_mode(tank)
	if not tank then
		return
	end
	if tank.driver_name ~= "" then
		tank.seat_mode = "inside"
	elseif m1a2c_tank.has_gunner(tank) then
		tank.seat_mode = "top_mg"
	else
		tank.seat_mode = "inside"
	end
end

local function mount_driver(tank, player)
	if not tank or not player or not player:is_player() then
		return false
	end
	local pname = player:get_player_name()
	if tank.driver_name ~= "" or m1a2c_tank.active_drivers[pname] then
		return false
	end

	ensure_top_mg(tank)
	tank.driver_name = pname
	tank.last_driver_name = pname
	tank.active_weapon = tank.active_weapon or "cannon"
	tank.scope_active = false
	tank.chase_cam = false
	tank.menu_touch_cd = 0
	tank.prev_ctrl = {aux1 = true, zoom = true, jump = true, LMB = true, RMB = true, sneak = true}
	tank.last_wield_idx = player:get_wield_index() or 1
	sync_tank_legacy_seat_mode(tank)

	local tpos = tank.object and tank.object:get_pos()
	local tyaw = tank.object and tank.object:get_yaw() or 0
	tank.chase_frac = tpos and compute_chase_target_frac(tpos, tyaw) or 1.0
	tank.last_cam_back = nil
	if not tank.top_mg_yaw then
		tank.top_mg_yaw = tyaw
	end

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
	return true
end

function m1a2c_tank.mount_gunner(tank, actor)
	if not tank or not actor or not actor:get_pos() then
		return false
	end
	if m1a2c_tank.has_gunner(tank) then
		return false
	end

	local is_player = actor.is_player and actor:is_player() or false
	local gname = is_player and actor:get_player_name() or ("__dummy_" .. tostring(math.random(100000, 999999)))
	if is_player and m1a2c_tank.active_drivers[gname] then
		return false
	end

	ensure_top_mg(tank)
	tank.gunner_obj = actor
	tank.gunner_is_player = is_player
	tank.gunner_name = gname
	tank.gunner_scope_active = false
	tank.gunner_aim_dir = nil
	tank.gunner_menu_touch_cd = 0
	tank.gunner_prev_ctrl = {aux1 = true, zoom = true, jump = true, LMB = true, RMB = true, sneak = true}
	tank.gunner_hud_timer = 0
	tank.gunner_aim_hud_timer = 0
	sync_tank_legacy_seat_mode(tank)

	local hull_yaw = (tank.object and tank.object:get_yaw()) or 0
	if not tank.top_mg_yaw then
		tank.top_mg_yaw = hull_yaw
	end

	if is_player then
		tank.gunner_last_wield_idx = actor:get_wield_index() or 1
		tank.gunner_target_yaw = actor:get_look_horizontal() or tank.top_mg_yaw
		local meta = actor:get_meta()
		local existing = meta:get_string("m1a2c_orig_vsize")
		local parsed_existing = (existing ~= "" and core.deserialize(existing)) or nil
		if not parsed_existing or (parsed_existing.x or 0) <= 0.05 or (parsed_existing.y or 0) <= 0.05 then
			local props = actor:get_properties()
			local vs = sanitize_visual_size(props and props.visual_size)
			meta:set_string("m1a2c_orig_vsize", core.serialize(vs))
		end
		m1a2c_tank.active_drivers[gname] = tank
		meta:set_string("m1a2c_in_tank", "1")
		equip_tank_hotbar(actor)
	else
		tank.gunner_target_yaw = tank.top_mg_yaw
	end

	apply_seat_transform(tank, actor)
	if is_player then
		apply_fov(tank, actor)
		m1a2c_tank.update_hud(tank, actor)
		if tank.driver_name ~= "" then
			core.chat_send_player(gname, S("Mounted top machine gun: Rotate 360° freely to fire independently!"))
			core.chat_send_player(tank.driver_name, S("A gunner climbed onto the top machine gun! It now rotates 360° independently."))
		end
	end
	m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.7, 20)
	return true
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
	set_mcl_player_attached(player, false)
	restore_player_local_animation(player)
	if mcl_fovapi and type(mcl_fovapi.apply_fov_effects) == "function" then
		pcall(mcl_fovapi.apply_fov_effects, player)
	end
	restore_tank_hotbar(player)
	player:get_meta():set_string("m1a2c_in_tank", "")
	m1a2c_tank.remove_hud(player)
	core.close_formspec(pname, "m1a2c_tank:panel")
end

function m1a2c_tank.eject_gunner(tank, actor_override)
	if not tank then
		return
	end
	local gobj = actor_override or tank.gunner_obj
	local gname = tank.gunner_name
	local was_player = tank.gunner_is_player

	if was_player and gname and gname ~= "" then
		m1a2c_tank.active_drivers[gname] = nil
	end
	tank.gunner_obj = nil
	tank.gunner_name = ""
	tank.gunner_is_player = false
	tank.gunner_scope_active = false
	tank.gunner_target_yaw = nil
	tank.gunner_aim_dir = nil
	tank.gunner_prev_ctrl = nil
	sync_tank_legacy_seat_mode(tank)

	if gobj and gobj:get_pos() then
		if was_player and gobj:is_player() then
			cleanup_player_tank_view(gobj)
		else
			if gobj:get_attach() then
				gobj:set_detach()
			end
			local ent = gobj:get_luaentity()
			local orig_vs = (ent and ent.orig_visual_size) or {x = 1, y = 1, z = 1}
			gobj:set_properties({visual_size = orig_vs})
			if gobj.set_bone_override then
				gobj:set_bone_override("Arm_Right", nil)
				gobj:set_bone_override("Arm_Left", nil)
			end
		end
		local tpos = tank.object and tank.object:get_pos()
		if tpos then
			local yaw = tank.object:get_yaw() or 0
			local side_x = -math.cos(yaw) * 3.2
			local side_z = -math.sin(yaw) * 3.2
			gobj:set_pos({x = tpos.x + side_x, y = tpos.y + 0.6, z = tpos.z + side_z})
		end
	end

	-- When back to <= 1 occupant, immediately return top MG lock cleanly to hull yaw
	if tank.object and tank.object:get_pos() then
		tank.top_mg_yaw = tank.object:get_yaw() or 0
		apply_top_mg_rotation(tank, 0)
	end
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
	tank.cam_1p_z = nil
	tank.cam_1p_y = nil
	tank.last_1p_z = nil
	tank.last_1p_y = nil
	sync_tank_legacy_seat_mode(tank)

	if tank.object then
		tank.last_cbox = nil
		tank.object:set_properties({collisionbox = DEFAULT_CBOX})
	end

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

local function eject_all_crew(tank)
	if not tank then
		return
	end
	if m1a2c_tank.has_gunner(tank) then
		m1a2c_tank.eject_gunner(tank)
	end
	if tank.driver_name and tank.driver_name ~= "" then
		m1a2c_tank.eject_driver(tank)
	end
end

function m1a2c_tank.set_gunner_aim(tank, dir_vec)
	if not tank or not dir_vec then
		return
	end
	local n = vector.normalize(dir_vec)
	tank.gunner_aim_dir = n
	if math.abs(n.x) + math.abs(n.z) > 0.001 then
		tank.gunner_target_yaw = core.dir_to_yaw({x = n.x, y = 0, z = n.z})
	end
end

function m1a2c_tank.fire_gunner_mg(tank, actor, dir_vec)
	if not tank or not actor then
		return false
	end
	return m1a2c_tank.fire_machine_gun(tank, actor, "top", dir_vec)
end

function m1a2c_tank.toggle_seat(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	local seat_mode = m1a2c_tank.get_actor_seat_mode(tank, player)

	local c = player:get_player_control() or {}
	local csnap = {
		sneak = c.sneak,
		jump = c.jump,
		aux1 = c.aux1,
		zoom = c.zoom,
		LMB = c.LMB,
		RMB = c.RMB,
	}
	local cwidx = player:get_wield_index() or 1

	if seat_mode == "inside" then
		if m1a2c_tank.has_gunner(tank) then
			core.chat_send_player(pname, S("Top turret is already occupied!"))
			return
		end
		-- Switch solo driver inside -> solo gunner on top turret
		tank.driver_name = ""
		tank.scope_active = false
		tank.cam_1p_z = nil
		tank.cam_1p_y = nil
		tank.last_1p_z = nil
		tank.last_1p_y = nil

		tank.gunner_obj = player
		tank.gunner_name = pname
		tank.gunner_is_player = true
		tank.gunner_scope_active = false
		tank.gunner_prev_ctrl = csnap
		tank.gunner_last_wield_idx = cwidx
		tank.top_mg_yaw = tank.object:get_yaw() or 0
		apply_top_mg_rotation(tank, 0)
		sync_tank_legacy_seat_mode(tank)

		core.chat_send_player(pname,
			S("Top turret position: You can only fire the top machine gun and are exposed to damage!"))
	else
		if tank.driver_name ~= "" and tank.driver_name ~= pname then
			core.chat_send_player(pname, S("Driver seat inside the tank is already occupied!"))
			return
		end
		-- Switch solo gunner on top turret -> solo driver inside hull
		tank.gunner_obj = nil
		tank.gunner_name = ""
		tank.gunner_is_player = false
		tank.gunner_scope_active = false
		tank.gunner_target_yaw = nil
		tank.gunner_aim_dir = nil

		tank.driver_name = pname
		tank.last_driver_name = pname
		tank.scope_active = false
		tank.prev_ctrl = csnap
		tank.last_wield_idx = cwidx
		tank.top_mg_yaw = tank.object:get_yaw() or 0
		apply_top_mg_rotation(tank, 0)
		sync_tank_legacy_seat_mode(tank)

		core.chat_send_player(pname,
			S("Returned inside armored hull: Protected from damage."))
	end

	apply_seat_transform(tank, player)
	apply_fov(tank, player)
	m1a2c_tank.play_sound("m1a2c_reload", tank.object:get_pos(), 0.7, 20)
	m1a2c_tank.update_hud(tank, player)
end

function m1a2c_tank.toggle_weapon(tank, player)
	if not tank or not player or m1a2c_tank.get_actor_seat_mode(tank, player) ~= "inside" then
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
	local seat_mode = m1a2c_tank.get_actor_seat_mode(tank, player)
	local cur = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active
	apply_scope(tank, player, not cur)
	m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.8, 16)
	m1a2c_tank.update_hud(tank, player)
end

function m1a2c_tank.toggle_camera_mode(tank, player)
	if not tank or not player or m1a2c_tank.get_actor_seat_mode(tank, player) ~= "inside" then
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
	local seat_mode = m1a2c_tank.get_actor_seat_mode(self_tank, shooter)
	if seat_mode == "top_mg" then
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
	local p_top = {x = pos.x, y = pos.y + 2.10, z = pos.z}
	local p_half = {x = pos.x, y = pos.y + 1.35, z = pos.z}
	local p_mid = {x = pos.x, y = pos.y + 0.6, z = pos.z}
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

local function is_1p_camera_mode(tank, actor)
	if not tank then
		return false
	end
	local seat_mode = actor and m1a2c_tank.get_actor_seat_mode(tank, actor) or tank.seat_mode
	local scope_active = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active
	return (seat_mode == "inside" and not tank.chase_cam) or scope_active == true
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

-- True ONLY for sheer walls > 2 blocks tall relative to climbable terrain immediately in front of them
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

-- Dynamically orient and adapt the elongated Z collisionbox so 1P camera sits inside it
-- without trapping the tank on mountain slopes, near-wall turns, or tight corridors
local function update_tank_collisionbox(tank, pos, yaw, aim_yaw, driver)
	if not tank or not tank.object or not pos then
		return HULL_FRONT_3P
	end
	if not driver or not is_1p_camera_mode(tank, driver) then
		apply_tank_cbox(tank, DEFAULT_CBOX)
		tank.safe_front_z = HULL_FRONT_3P
		return HULL_FRONT_3P
	end

	local orient_yaw = aim_yaw or yaw or 0
	local fwd = core.yaw_to_dir(orient_yaw)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local pname = (driver.is_player and driver:is_player()) and driver:get_player_name() or (tank.driver_name or "")
	local seat_mode = m1a2c_tank.get_actor_seat_mode(tank, driver)
	local safe_f = HULL_FRONT_1P
	if seat_mode == "top_mg" and tank.gunner_scope_active then
		safe_f = 2.65
	end
	local tank_ground_y = math.floor(pos.y - 0.1 + 0.5)
	local fwd_voxel_half = 0.5 * (math.abs(fwd.x) + math.abs(fwd.z))

	-- 1) Climbable mountain / hill slopes: retract front nose before upper steps block stepheight=2.15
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
					safe_f = math.min(safe_f, math.max(1.60, face_dist - 0.15))
					slope_hit = true
					break
				end
			end
			if slope_hit then
				break
			end
		end
	end

	-- 2) Prevent box expansion from embedding inside a close wall or pillar when rotating in place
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
							safe_f = math.min(safe_f, math.max(1.60, hdist - 0.12))
						end
						break
					end
				end
			end
		end
	end

	-- 3) Fit rotated AABB cleanly inside narrow canyons, forests, or diagonal corridors
	local candidate_f = safe_f
	local min_x, min_z, max_x, max_z = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, candidate_f)
	if candidate_f > 2.0 and aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
		for _, try_f in ipairs({5.8, 4.8, 3.8, 2.9, 2.2, 1.60}) do
			if try_f < candidate_f then
				local tx1, tz1, tx2, tz2 = compute_oriented_aabb(fwd, right, HULL_HALF_W, HULL_BACK_Z, try_f)
				candidate_f = try_f
				min_x, min_z, max_x, max_z = tx1, tz1, tx2, tz2
				if try_f <= 1.65 or not aabb_extension_overlaps_wall(pos, right, min_x, min_z, max_x, max_z, pname) then
					break
				end
			end
		end
	end

	apply_tank_cbox(tank, {min_x, 0.0, min_z, max_x, 3.05, max_z})
	tank.safe_front_z = candidate_f
	return candidate_f
end

-- Keep 1st-person look-swing & steep climb from clipping into blocks OR showing the cannon/turret
local function update_1p_safe_camera(tank, pos, driver, aim_yaw, dtime, safe_front_z)
	if not tank or not driver or m1a2c_tank.get_actor_seat_mode(tank, driver) ~= "inside" then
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

	-- Elevate above the 3.29m tank & cannon ONLY if tightly retracted behind barrel-clear zone (cur_z < 6.05)
	local cur_y = base_y
	if cur_z < 6.05 then
		cur_y = 2.15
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

-- Secondary brake: stop the tank before the 1st-person camera hits a wall > 2 blocks high (mountain slopes stay unlocked)
local function is_1p_camera_blocked(tank, pos, driver, move_dir, step_dist)
	if not is_1p_camera_mode(tank, driver) or not move_dir then
		return false
	end
	local cam_pos = m1a2c_tank.get_camera_eye_pos(tank, driver)
	if not cam_pos then
		return false
	end

	local seat_mode = m1a2c_tank.get_actor_seat_mode(tank, driver)
	local scope_active = (seat_mode == "top_mg") and tank.gunner_scope_active or tank.scope_active
	local pname = (driver.is_player and driver:is_player()) and driver:get_player_name() or (tank.driver_name or "")
	local forward_reach = 1.25 + step_dist
	local perp_limit = 1.15
	local perp_limit_sq = perp_limit * perp_limit
	local tank_ground_y = math.floor(pos.y - 0.1 + 0.5)

	local props = driver:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local base_eye_y = (seat_mode == "top_mg") and cam_pos.y or (pos.y + 0.8 + eye_h + (scope_active and 0.8 or 0.6))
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

-- Detect when 3rd-person camera or upper hull is pushed/crowded by blocks or dense forest
local function is_3p_camera_obstructed(tank, pos, driver, chase_obstructed, moving, hor_speed)
	if chase_obstructed then
		return true
	end
	local cam_pos = m1a2c_tank.get_camera_eye_pos(tank, driver)
	if not cam_pos then
		return false
	end

	-- 1) Check volume around 3rd-person camera (never false-trigger on flat ground or 1-2 block bumps)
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
					if def and (def.walkable or is_tree_node(node.name)) then
						return true
					end
				end
			end
		end
	end

	-- 2) Check upper & lower sight corridors from tank turret/center to 3P camera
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
					if def and (def.walkable or is_tree_node(node.name)) then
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

	-- 3) Check dense trees / tall walls crowding or colliding against the tank in 3rd-person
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
				if def and (def.walkable or is_tree_node(node.name)) then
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

local function has_tree_under_tank(pos, yaw, pname, front_reach)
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
				if node and is_tree_node(node.name) and (not pname or pname == "" or not core.is_protected(np, pname)) then
					return true
				end
			end
		end
	end
	return false
end

local function crush_trees_on_contact(tank, pos, yaw, move_dir, pname, front_reach, vy, on_tree, snow_blocked)
	local fwd = core.yaw_to_dir(yaw or 0)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	local mlen = move_dir and math.sqrt(move_dir.x * move_dir.x + move_dir.z * move_dir.z) or 0
	local mdir = (mlen > 0.01) and {x = move_dir.x / mlen, y = 0, z = move_dir.z / mlen} or nil
	local mright = mdir and {x = mdir.z, y = 0, z = -mdir.x} or nil
	local default_front = 5.6
	local hull_under_max_f = math.max(3.8, front_reach or 3.8)
	local max_f = mdir and math.max(default_front, (front_reach or (tank and tank.safe_front_z) or HULL_FRONT_1P) + 1.25) or math.max(default_front, front_reach or default_front)
	local crushed = false
	local crushed_under = false
	local crushed_cols = {}
	local seen = {}

	local falling_or_on_tree = (vy and math.abs(vy) > 1.0) or on_tree or false
	local min_dy_under = falling_or_on_tree and -6 or -2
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

		if is_tree_node(node.name) then
			if not pname or pname == "" or not core.is_protected(np, pname) then
				local drops = core.get_node_drops(node.name, "")
				core.remove_node(np)
				crushed = true
				crushed_cols[wx .. "," .. wz] = true
				if dy <= 0 and f_dist <= hull_under_max_f then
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
					texture = "m1a2c_smoke_particle.png",
				})
			end
		elseif is_snow_node(node.name) then
			local col_key = wx .. "," .. wz
			-- Break snow ONLY when obstructing movement (dy = 1..3), sitting over a tree/crushed canopy, or stacked/floating above ground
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

	-- Sweep across full visual hull, tracks, cannon & active collisionbox footprint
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

	-- If any tree (or snow directly on a tree) was touched beneath treads, finish clearing down to ground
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

	-- Also sweep along movement vector when strafing/reversing at an angle to aim heading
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

local function eject_player_by_role(tank, player)
	if not tank or not player or not player:is_player() then
		return
	end
	local pname = player:get_player_name()
	if tank.driver_name == pname then
		m1a2c_tank.eject_driver(tank, player)
	elseif tank.gunner_is_player and tank.gunner_name == pname then
		m1a2c_tank.eject_gunner(tank, player)
	end
end

-- Separate Roof-Mounted Top Machine Gun Sub-Entity (main turret & cannon stay locked to hull; ONLY top MG swivels 360° on its pintle base)
core.register_entity("m1a2c_tank:top_mg", {
	initial_properties = {
		physical = false,
		collide_with_objects = false,
		pointable = false,
		visual = "mesh",
		mesh = "m1a2c_top_mg.obj",
		textures = {"m1a2c_tank_desert.png"},
		backface_culling = false,
		visual_size = {x = 1, y = 1, z = 1},
		static_save = false,
	},
	tank_obj = nil,
	on_activate = function(self)
		self.object:set_armor_groups({immortal = 1})
	end,
	on_step = function(self)
		if not self.tank_obj or not self.tank_obj:get_pos() then
			self.object:remove()
		end
	end,
})

-- Main M1A2C Tank Entity (Hull + Main Turret + 120mm Cannon + Stationary Roof Pintle Base)
core.register_entity("m1a2c_tank:tank", {
	initial_properties = {
		physical = true,
		collide_with_objects = true,
		hp_max = m1a2c_tank.MAX_HP,
		visual = "mesh",
		mesh = "m1a2c_hull.obj",
		textures = {"m1a2c_tank_desert.png"},
		backface_culling = false,
		visual_size = {x = 15, y = 15, z = 15},
		collisionbox = DEFAULT_CBOX,
		selectionbox = {-2.2, 0.0, -2.2, 2.2, 3.2, 2.2},
		stepheight = 2.15,
	},

	hp = m1a2c_tank.MAX_HP,
	fuel = m1a2c_tank.MAX_FUEL,
	bullets = m1a2c_tank.MAX_BULLETS,
	shells = m1a2c_tank.MAX_SHELLS,
	driver_name = "",
	gunner_obj = nil,
	gunner_name = "",
	gunner_is_player = false,
	gunner_scope_active = false,
	gunner_target_yaw = nil,
	gunner_aim_dir = nil,
	top_mg_obj = nil,
	top_mg_yaw = nil,
	last_top_mg_deg = 0,
	seat_mode = "inside",
	active_weapon = "cannon",
	scope_active = false,
	cannon_cd = 0,
	mg_cd = 0,
	top_mg_cd = 0,
	hud_timer = 0,
	aim_hud_timer = 0,
	gunner_hud_timer = 0,
	gunner_aim_hud_timer = 0,
	gunner_menu_touch_cd = 0,
	engine_timer = 0,
	fuel_warn_cd = 0,
	water_warn_cd = 0,
	flooded = false,
	cam_warn_cd = 0,
	cam_obstruct_time = 0,
	tree_sound_cd = 0,
	prev_ctrl = nil,
	gunner_prev_ctrl = nil,

	on_activate = function(self, staticdata)
		self.object:set_acceleration({x = 0, y = -14.0, z = 0})
		self.object:set_armor_groups({fleshy = 35})
		self.last_cbox = nil
		apply_tank_cbox(self, DEFAULT_CBOX)
		self.object:set_properties({
			stepheight = 2.15,
		})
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
		self.gunner_prev_ctrl = {}
		self.top_mg_yaw = self.object:get_yaw() or 0
		ensure_top_mg(self)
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
		eject_all_crew(self)
		if self.top_mg_obj then
			self.top_mg_obj:remove()
			self.top_mg_obj = nil
		end
	end,

	on_rightclick = function(self, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		local cname = clicker:get_player_name()
		local has_driver = (self.driver_name ~= "")
		local has_gunner = m1a2c_tank.has_gunner(self)

		if cname == self.driver_name then
			-- Tapping/holding screen while inside ONLY fires
			fire_active_weapon(self, clicker)
		elseif self.gunner_is_player and cname == self.gunner_name then
			m1a2c_tank.fire_machine_gun(self, clicker, "top")
		elseif not has_driver then
			mount_driver(self, clicker)
		elseif not has_gunner then
			m1a2c_tank.mount_gunner(self, clicker)
		else
			core.chat_send_player(cname, S("Tank is full (driver and top gunner seats occupied)."))
		end
	end,

	on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir, damage)
		if puncher and puncher:is_player() then
			local pname = puncher:get_player_name()
			local wielded = puncher:get_wielded_item()
			local wname = wielded:get_name()

			-- Easy pick up / removal: hold Sneak + touch/punch the M1A2C Tank
			if puncher:get_player_control().sneak then
				if self.driver_name ~= "" or (m1a2c_tank.has_gunner(self) and self.gunner_is_player) then
					core.chat_send_player(pname, S("Cannot pick up a tank while someone is inside."))
					return true
				end
				local pos = self.object:get_pos()
				if pos and core.is_protected(pos, pname) then
					core.chat_send_player(pname, S("Area is protected."))
					return true
				end

				if m1a2c_tank.has_gunner(self) and not self.gunner_is_player then
					m1a2c_tank.eject_gunner(self)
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
				if self.top_mg_obj then
					self.top_mg_obj:remove()
					self.top_mg_obj = nil
				end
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
				eject_all_crew(self)
				if self.top_mg_obj then
					self.top_mg_obj:remove()
					self.top_mg_obj = nil
				end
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
		self.top_mg_cd = math.max(0, (self.top_mg_cd or 0) - dtime)
		self.fuel_warn_cd = math.max(0, self.fuel_warn_cd - dtime)
		self.water_warn_cd = math.max(0, (self.water_warn_cd or 0) - dtime)
		self.cam_warn_cd = math.max(0, (self.cam_warn_cd or 0) - dtime)
		self.tree_sound_cd = math.max(0, (self.tree_sound_cd or 0) - dtime)
		self.menu_touch_cd = math.max(0, (self.menu_touch_cd or 0) - dtime)
		self.gunner_menu_touch_cd = math.max(0, (self.gunner_menu_touch_cd or 0) - dtime)

		local pos = self.object:get_pos()
		if not pos then
			return
		end

		local top_mg_obj = ensure_top_mg(self)
		local in_water, water_below, flooded = check_tank_water(pos)
		local prev_flooded = (self.flooded == true)
		self.flooded = flooded
		self.tree_touch_timer = (self.tree_touch_timer or 0.08) + dtime

		-- Validate Driver slot (inside hull)
		local driver = nil
		if self.driver_name ~= "" then
			driver = core.get_player_by_name(self.driver_name)
			if not driver or not driver:is_player() or driver:get_attach() ~= self.object then
				m1a2c_tank.eject_driver(self, driver)
				driver = nil
			end
		end

		-- Validate Gunner slot (on roof-mounted top .50 cal MG)
		local gunner = self.gunner_obj
		if gunner then
			local gpos = gunner:get_pos()
			local expected_att = top_mg_obj or self.object
			if not gpos or (self.gunner_is_player and (not gunner:is_player())) or gunner:get_attach() ~= expected_att then
				m1a2c_tank.eject_gunner(self, gunner)
				gunner = nil
			end
		end

		local has_driver = (driver ~= nil)
		local has_gunner = (gunner ~= nil)
		-- Single-player parity: ONLY unlock independent 360 top MG rotation when 2 occupants are aboard (or dummy bot defends parked hull)
		local independent_top_mg = (has_driver and has_gunner) or (not has_driver and has_gunner and not self.gunner_is_player)

		-- Handle Driver exit right away if Sneak pressed
		if has_driver then
			local dctrl = driver:get_player_control()
			local dprev = self.prev_ctrl or {}
			if dctrl.sneak and not dprev.sneak then
				m1a2c_tank.eject_driver(self, driver)
				driver = nil
				has_driver = false
				independent_top_mg = (not has_driver and has_gunner and not self.gunner_is_player)
			end
		end

		-- Handle 2nd Player Gunner controls independently (only when a separate Driver is in hull)
		if has_driver and has_gunner and self.gunner_is_player then
			local gctrl = gunner:get_player_control()
			local gprev = self.gunner_prev_ctrl or {}
			if gctrl.sneak and not gprev.sneak then
				m1a2c_tank.eject_gunner(self, gunner)
				gunner = nil
				has_gunner = false
				independent_top_mg = false
			else
				if gctrl.jump and not gprev.jump then
					m1a2c_tank.toggle_seat(self, gunner)
				end
				if gctrl.aux1 and not gprev.aux1 then
					m1a2c_tank.show_control_panel(self, gunner)
				end
				if gctrl.zoom and not gprev.zoom then
					m1a2c_tank.toggle_scope(self, gunner)
				end
				local gwidx = gunner:get_wield_index()
				if gwidx ~= self.gunner_last_wield_idx then
					self.gunner_last_wield_idx = gwidx
					if gwidx == 2 then
						m1a2c_tank.toggle_scope(self, gunner)
					elseif gwidx == 4 then
						m1a2c_tank.toggle_seat(self, gunner)
					elseif gwidx == 5 then
						self.gunner_menu_touch_cd = 0.35
						m1a2c_tank.show_control_panel(self, gunner)
					end
				end
				if gctrl.LMB or gctrl.RMB then
					if gwidx == 5 then
						local fresh_tap = (gctrl.LMB and not gprev.LMB) or (gctrl.RMB and not gprev.RMB)
						if fresh_tap and self.gunner_menu_touch_cd <= 0 then
							self.gunner_menu_touch_cd = 0.35
							m1a2c_tank.show_control_panel(self, gunner)
						end
					else
						m1a2c_tank.fire_machine_gun(self, gunner, "top")
					end
				end

				self.gunner_aim_hud_timer = (self.gunner_aim_hud_timer or 0) + dtime
				if m1a2c_tank.is_3p_aim(self, gunner) and self.gunner_aim_hud_timer >= 0.05 then
					self.gunner_aim_hud_timer = 0
					m1a2c_tank.update_3p_aim_hud(self, gunner)
				end

				enforce_mineclonia_camera_state(self, gunner)
				set_mcl_player_attached(gunner, true)
				local g_need_freeze = false
				if gunner.get_animation then
					local anim_range, anim_speed = gunner:get_animation()
					if (anim_speed or 0) ~= 0 or (anim_range and anim_range.x ~= anim_range.y) then
						g_need_freeze = true
					end
				end
				if not g_need_freeze and gunner.get_local_animation then
					local idle, walk, _, _, lspeed = gunner:get_local_animation()
					if (lspeed or 0) ~= 0 or not idle or idle.x ~= idle.y or not walk or walk.x ~= walk.y then
						g_need_freeze = true
					end
				end
				if g_need_freeze then
					freeze_turret_player_pose(gunner)
				end

				self.gunner_hud_timer = (self.gunner_hud_timer or 0) + dtime
				if self.gunner_hud_timer >= 0.15 then
					self.gunner_hud_timer = 0
					m1a2c_tank.update_hud(self, gunner)
					hide_mcl_wield_entity(gunner)
				end

				self.gunner_prev_ctrl = {
					sneak = gctrl.sneak,
					jump = gctrl.jump,
					aux1 = gctrl.aux1,
					zoom = gctrl.zoom,
					LMB = gctrl.LMB,
					RMB = gctrl.RMB,
				}
			end
		end

		-- Determine primary driving/hull controller: Driver inside, OR Solo human Gunner
		local controller = driver or (has_gunner and self.gunner_is_player and gunner or nil)
		local yaw = self.object:get_yaw() or 0

		if not controller then
			apply_tank_cbox(self, DEFAULT_CBOX)
			local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
			local vy = water_below and math.min(cur_vel.y, -2.6) or cur_vel.y
			if math.abs(vy) > 1.0 or self.tree_touch_timer >= 0.12 then
				self.tree_touch_timer = 0
				crush_trees_on_contact(self, pos, yaw, nil, self.last_driver_name or "", 5.6, vy, false, false)
			end
			self.object:set_velocity({x = cur_vel.x * 0.8, y = vy, z = cur_vel.z * 0.8})

			-- Top MG rotation when hull has no human controller (0 occupants = locked 0; dummy bot = 360 aim)
			if independent_top_mg and has_gunner then
				local target_mgyaw = self.gunner_target_yaw or self.top_mg_yaw or yaw
				local cur_mgyaw = self.top_mg_yaw or yaw
				local tdiff = ((target_mgyaw - cur_mgyaw + math.pi) % (2 * math.pi)) - math.pi
				local max_tturn = 14.0 * dtime
				if math.abs(tdiff) <= max_tturn then
					cur_mgyaw = target_mgyaw
				elseif tdiff > 0 then
					cur_mgyaw = cur_mgyaw + max_tturn
				else
					cur_mgyaw = cur_mgyaw - max_tturn
				end
				self.top_mg_yaw = cur_mgyaw
				local rel_yaw = ((cur_mgyaw - yaw + math.pi) % (2 * math.pi)) - math.pi
				apply_top_mg_rotation(self, -math.deg(rel_yaw))
			else
				self.top_mg_yaw = yaw
				apply_top_mg_rotation(self, 0)
			end
			return
		end

		-- Controller exit check (when Solo Gunner presses Sneak)
		local ctrl = controller:get_player_control()
		local prev = (controller == gunner) and (self.gunner_prev_ctrl or {}) or (self.prev_ctrl or {})
		if controller == gunner and ctrl.sneak and not prev.sneak then
			m1a2c_tank.eject_gunner(self, controller)
			return
		end

		local ctrl_seat = m1a2c_tank.get_actor_seat_mode(self, controller)
		local ctrl_name = controller:get_player_name()

		-- Toggle Seat (Inside <-> Top Machine Gun) with Jump / Space
		if ctrl.jump and not prev.jump then
			m1a2c_tank.toggle_seat(self, controller)
			ctrl_seat = m1a2c_tank.get_actor_seat_mode(self, controller)
		end

		-- Open M1A2C Tank Menu via dedicated Aux1 / E button
		if ctrl.aux1 and not prev.aux1 then
			m1a2c_tank.show_control_panel(self, controller)
		end

		-- Toggle Telescopic Sight with Zoom / Z
		if ctrl.zoom and not prev.zoom then
			m1a2c_tank.toggle_scope(self, controller)
		end

		-- Direct clickable HUD Hotbar Buttons (Slots 2..5 execute actions immediately!)
		local widx = controller:get_wield_index()
		local is_cur_gunner = (self.gunner_is_player and controller == self.gunner_obj)
		local last_widx = is_cur_gunner and self.gunner_last_wield_idx or self.last_wield_idx
		if widx ~= last_widx then
			if is_cur_gunner then
				self.gunner_last_wield_idx = widx
			else
				self.last_wield_idx = widx
			end
			if widx == 2 then
				m1a2c_tank.toggle_scope(self, controller)
			elseif widx == 3 and ctrl_seat == "inside" then
				m1a2c_tank.toggle_weapon(self, controller)
			elseif widx == 4 then
				m1a2c_tank.toggle_seat(self, controller)
				ctrl_seat = m1a2c_tank.get_actor_seat_mode(self, controller)
			elseif widx == 5 then
				self.menu_touch_cd = 0.35
				m1a2c_tank.show_control_panel(self, controller)
			end
		end

		-- Pressing or holding the screen fires active weapon, OR re-opens menu when existing slot [5] button is touched
		if ctrl.LMB or ctrl.RMB then
			if widx == 5 then
				local fresh_tap = (ctrl.LMB and not prev.LMB) or (ctrl.RMB and not prev.RMB)
				if fresh_tap and self.menu_touch_cd <= 0 then
					self.menu_touch_cd = 0.35
					m1a2c_tank.show_control_panel(self, controller)
				end
			else
				if ctrl_seat == "top_mg" then
					m1a2c_tank.fire_machine_gun(self, controller, "top")
				elseif self.active_weapon == "cannon" then
					m1a2c_tank.fire_cannon(self, controller)
				else
					m1a2c_tank.fire_machine_gun(self, controller, "coaxial")
				end
			end
		end

		-- Improved Mobility: M1A2C Tank hull steers & moves toward controller's look/aim yaw (engine shuts off if flooded)
		local phys = controller:get_physics_override()
		local base_player_speed = 4.0 * ((phys and phys.speed) or 1.0)
		local tank_speed = base_player_speed * 3.0
		if in_water then
			tank_speed = tank_speed * 0.40
		end

		local aim_yaw = controller:get_look_horizontal() or yaw
		if self.flooded then
			if not prev_flooded then
				m1a2c_tank.play_sound("m1a2c_click", pos, 0.9, 24)
				self.water_warn_cd = 4.0
				core.chat_send_player(ctrl_name, core.colorize("#FF453A", S("Engine flooded! Tank stopped in deep water.")))
				m1a2c_tank.update_hud(self, controller)
				if has_driver and has_gunner and self.gunner_is_player then
					m1a2c_tank.update_hud(self, gunner)
				end
			end
		else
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
		end

		-- Independent 360 top MG rotation ONLY when 2 occupants are aboard; main turret & cannon stay locked 1:1 with hull
		if independent_top_mg and has_gunner then
			local target_mgyaw = (self.gunner_is_player and gunner:get_look_horizontal()) or self.gunner_target_yaw or self.top_mg_yaw or yaw
			local cur_mgyaw = self.top_mg_yaw or yaw
			local tdiff = ((target_mgyaw - cur_mgyaw + math.pi) % (2 * math.pi)) - math.pi
			local max_tturn = 14.0 * dtime
			if math.abs(tdiff) <= max_tturn then
				cur_mgyaw = target_mgyaw
			elseif tdiff > 0 then
				cur_mgyaw = cur_mgyaw + max_tturn
			else
				cur_mgyaw = cur_mgyaw - max_tturn
			end
			self.top_mg_yaw = cur_mgyaw
			local rel_yaw = ((cur_mgyaw - yaw + math.pi) % (2 * math.pi)) - math.pi
			apply_top_mg_rotation(self, -math.deg(rel_yaw))
		else
			self.top_mg_yaw = yaw
			apply_top_mg_rotation(self, 0)
		end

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

		local safe_front_z = update_tank_collisionbox(self, pos, yaw, aim_yaw, controller)
		update_1p_safe_camera(self, pos, controller, aim_yaw, dtime, safe_front_z)

		local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local vy = water_below and math.min(cur_vel.y, -2.6) or cur_vel.y
		local hor_speed = math.sqrt(cur_vel.x * cur_vel.x + cur_vel.z * cur_vel.z)
		local moving = false
		local on_tree = has_tree_under_tank(pos, aim_yaw, ctrl_name, safe_front_z)

		if self.flooded then
			self.move_time = 0
			local brake = math.max(0, 1 - 12.0 * dtime)
			local bx = cur_vel.x * brake
			local bz = cur_vel.z * brake
			if math.abs(bx) < 0.08 then bx = 0 end
			if math.abs(bz) < 0.08 then bz = 0 end
			self.object:set_velocity({x = bx, y = vy, z = bz})
			if move_len > 0 and (self.water_warn_cd or 0) <= 0 then
				self.water_warn_cd = 4.0
				core.chat_send_player(ctrl_name, core.colorize("#FF453A", S("Engine flooded! You cannot drive this tank in deep water.")))
			end
		elseif move_len > 0 then
			self.move_time = (self.move_time or 0) + dtime
			if self.fuel > 0 then
				local move_dir = {x = move_vec.x / move_len, y = 0, z = move_vec.z / move_len}
				local snow_blocked = (self.move_time >= 0.14) and (hor_speed < tank_speed * 0.45)
				-- Destroy trees & obstructing snow along active collisionbox, treads, and movement path
				crush_trees_on_contact(self, pos, aim_yaw, move_dir, ctrl_name, safe_front_z, vy, on_tree, snow_blocked)

				local speed_mult = 1.0
				if fwd_input < 0 and strafe_input == 0 then
					speed_mult = 0.80
				elseif fwd_input == 0 and strafe_input ~= 0 then
					speed_mult = 0.88
				end

				local step_dist = tank_speed * speed_mult * math.max(dtime, 0.05)
				if is_1p_camera_blocked(self, pos, controller, move_dir, step_dist) then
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
				if math.abs(vy) > 1.0 or on_tree or (self.tree_touch_timer or 0) >= 0.08 then
					self.tree_touch_timer = 0
					crush_trees_on_contact(self, pos, aim_yaw, nil, ctrl_name, math.max(5.6, safe_front_z or 5.6), vy, on_tree, false)
				end
				self.object:set_velocity({x = 0, y = vy, z = 0})
				if self.fuel_warn_cd <= 0 then
					self.fuel_warn_cd = 4.0
					core.chat_send_player(ctrl_name, S("Out of fuel! Refuel the tank with military gasoline."))
				end
			end
		else
			self.move_time = 0
			local vel_dir = (hor_speed > 0.35) and {x = cur_vel.x / hor_speed, y = 0, z = cur_vel.z / hor_speed} or nil
			if vel_dir or math.abs(vy) > 1.0 or on_tree or (self.tree_touch_timer or 0) >= 0.08 then
				self.tree_touch_timer = 0
				crush_trees_on_contact(self, pos, aim_yaw, vel_dir, ctrl_name, math.max(5.6, safe_front_z or 5.6), vy, on_tree, false)
			end
			if hor_speed > 0.25 and is_1p_camera_mode(self, controller) then
				local vel_dir_brake = {x = cur_vel.x / hor_speed, y = 0, z = cur_vel.z / hor_speed}
				local step_dist = hor_speed * math.max(dtime, 0.05)
				if is_1p_camera_blocked(self, pos, controller, vel_dir_brake, step_dist) then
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
		local chase_obstructed = false
		if ctrl_seat == "inside" and self.chase_cam and not self.scope_active then
			local target_frac = compute_chase_target_frac(pos, aim_yaw)
			local cur_frac = self.chase_frac or 1.0
			local cam_blend = (target_frac < cur_frac) and math.min(1, 18.0 * dtime) or math.min(1, 6.0 * dtime)
			self.chase_frac = cur_frac + (target_frac - cur_frac) * cam_blend
			local new_back, new_up = get_chase_offsets(self)
			if math.abs(new_back - (self.last_cam_back or -999)) > 0.14 then
				self.last_cam_back = new_back
				controller:set_eye_offset({x = 0, y = new_up * 10, z = -new_back * 10}, {x = 0, y = 32, z = -180}, {x = 0, y = 26, z = 140})
			end
			if target_frac <= 0.86 or new_back <= 4.4 then
				chase_obstructed = true
			end
		end

		if m1a2c_tank.is_3p_aim(self, controller) then
			self.aim_hud_timer = (self.aim_hud_timer or 0) + dtime
			if self.aim_hud_timer >= 0.05 then
				self.aim_hud_timer = 0
				m1a2c_tank.update_3p_aim_hud(self, controller)
			end

			-- Detect on every step when 3rd-person camera/hull is squeezed by dense terrain or colliding blocks
			if is_3p_camera_obstructed(self, pos, controller, chase_obstructed, moving, hor_speed) then
				self.cam_obstruct_time = (self.cam_obstruct_time or 0) + dtime
				if self.cam_obstruct_time >= 0.15 and (self.cam_warn_cd or 0) <= 0 then
					self.cam_warn_cd = 10.0
					self.cam_obstruct_time = 0
					core.chat_send_player(ctrl_name, core.colorize("#FF4444",
						S("Warning: Switch to first-person mode because you are passing through dense terrain and it may affect visual quality.")))
				end
			else
				self.cam_obstruct_time = math.max(0, (self.cam_obstruct_time or 0) - dtime * 0.4)
			end
		else
			self.cam_obstruct_time = 0
		end

		enforce_mineclonia_camera_state(self, controller)

		if ctrl_seat == "top_mg" then
			set_mcl_player_attached(controller, true)
			local need_freeze = false
			if controller.get_animation then
				local anim_range, anim_speed = controller:get_animation()
				if (anim_speed or 0) ~= 0 or (anim_range and anim_range.x ~= anim_range.y) then
					need_freeze = true
				end
			end
			if not need_freeze and controller.get_local_animation then
				local idle, walk, _, _, lspeed = controller:get_local_animation()
				if (lspeed or 0) ~= 0 or not idle or idle.x ~= idle.y or not walk or walk.x ~= walk.y then
					need_freeze = true
				end
			end
			if need_freeze then
				freeze_turret_player_pose(controller)
			end
		end

		-- Refresh HUD smoothly
		self.hud_timer = self.hud_timer + dtime
		if self.hud_timer >= 0.15 then
			self.hud_timer = 0
			m1a2c_tank.update_hud(self, controller)
			if ctrl_seat == "top_mg" then
				hide_mcl_wield_entity(controller)
			end
		end

		local ctrl_snap = {
			sneak = ctrl.sneak,
			jump = ctrl.jump,
			aux1 = ctrl.aux1,
			zoom = ctrl.zoom,
			LMB = ctrl.LMB,
			RMB = ctrl.RMB,
		}
		if self.gunner_is_player and controller == self.gunner_obj then
			self.gunner_prev_ctrl = ctrl_snap
		else
			self.prev_ctrl = ctrl_snap
		end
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
		eject_player_by_role(tank, player)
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
		eject_player_by_role(tank, player)
	end
end)

core.register_on_dieplayer(function(player)
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers[pname]
	if tank then
		eject_player_by_role(tank, player)
	else
		restore_tank_hotbar(player)
	end
end)

core.register_on_joinplayer(function(player)
	local meta = player:get_meta()
	if meta:get_string("m1a2c_in_tank") == "1"
			or meta:get_string("m1a2c_saved_hotbar") ~= ""
			or meta:get_string("m1a2c_orig_vsize") ~= ""
			or meta:get_string("m1a2c_orig_local_anim") ~= "" then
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
		local is_drv = valid_tank and (tank.driver_name == pname)
		local is_gnr = valid_tank and (tank.gunner_is_player and tank.gunner_name == pname)
		local expected_parent = is_drv and tank.object or (is_gnr and (tank.top_mg_obj or tank.object) or nil)
		if not player or not player:is_player() or not valid_tank or not expected_parent or player:get_attach() ~= expected_parent then
			if player and player:is_player() then
				cleanup_player_tank_view(player)
			else
				m1a2c_tank.active_drivers[pname] = nil
			end
			if tank then
				if tank.driver_name == pname then
					tank.driver_name = ""
				end
				if tank.gunner_is_player and tank.gunner_name == pname then
					tank.gunner_obj = nil
					tank.gunner_name = ""
					tank.gunner_is_player = false
					tank.gunner_scope_active = false
				end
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

-- Guard Mineclonia FOV/sprint modifiers from overriding tank camera while driving
core.register_on_mods_loaded(function()
	if mcl_fovapi then
		for _, fn_name in ipairs({"apply_fov_effects", "update_fov", "apply_fov", "add_modifier", "remove_modifier"}) do
			local orig = mcl_fovapi[fn_name]
			if type(orig) == "function" then
				mcl_fovapi[fn_name] = function(player, ...)
					if player and player.is_player and player:is_player()
							and m1a2c_tank.active_drivers[player:get_player_name()] then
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
					and m1a2c_tank.active_drivers[player:get_player_name()] then
				return orig_sprint(player, false, ...)
			end
			return orig_sprint(player, sprinting, ...)
		end
	end
end)
