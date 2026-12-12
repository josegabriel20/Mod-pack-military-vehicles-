-- spawn_player/init.lua
-- Spawns an allied dummy gunner (/spawn_dummy) that locates an M1A2C Tank,
-- climbs onto the 360-degree top turret, and automatically engages nearby enemies.

local S = core.get_translator("spawn_player")

spawn_player = spawn_player or {}
spawn_player.active_dummies = spawn_player.active_dummies or {}

local DEFAULT_MESH = "character.b3d"
local DEFAULT_TEXTURES = {"character.png"}
local HAS_MESH_SUPPORT = false

local ENEMY_NAME_PATTERNS = {
	"zombie", "skeleton", "creeper", "spider", "monster", "hostile", "enemy",
	"pillager", "vindicator", "evoker", "witch", "slime", "blaze", "ghast",
	"wither", "enderman", "piglin", "hoglin", "zoglin", "drowned", "husk",
	"stray", "phantom", "ravager", "vex", "guardian", "silverfish", "endermite",
	"shulker", "warden", "breeze", "bogged", "mutant", "raider", "bandit",
	"goblin", "orc", "troll",
}

local EXCLUDED_PATTERNS = {
	"m1a2c_tank:", "ztd05_vn16:", "spawn_player:", "__builtin:",
	"arrow", "fireball", "snowball", "thrown", "ender_pearl",
	"xp_orb", "experience", "itemframe", "armor_stand", "painting",
	"boat", "cart", "tnt", "falling",
}

core.register_on_mods_loaded(function()
	local function pick_from_registry(reg)
		if type(reg) ~= "table" then
			return false
		end
		for mesh_name, def in pairs(reg) do
			if type(mesh_name) == "string" and mesh_name ~= "" and type(def) == "table" then
				DEFAULT_MESH = mesh_name
				if type(def.textures) == "table" and #def.textures > 0 then
					DEFAULT_TEXTURES = table.copy(def.textures)
				end
				HAS_MESH_SUPPORT = true
				return true
			end
		end
		return false
	end

	if mcl_player and pick_from_registry(mcl_player.registered_player_models) then
		return
	end
	if player_api and pick_from_registry(player_api.registered_models) then
		return
	end
	if sv_player and pick_from_registry(sv_player.registered_models) then
		return
	end
	if core.get_modpath("default") or core.get_modpath("mcl_core") or core.get_modpath("sv_core") then
		HAS_MESH_SUPPORT = true
	end
end)

local function build_appearance_from_player(player)
	local mesh = DEFAULT_MESH
	local textures = table.copy(DEFAULT_TEXTURES)
	local use_mesh = HAS_MESH_SUPPORT

	if player and player.is_player and player:is_player() then
		local props = player:get_properties()
		if props and type(props.mesh) == "string" and props.mesh ~= "" then
			mesh = props.mesh
			use_mesh = true
			if type(props.textures) == "table" and #props.textures > 0 then
				local copied = {}
				for i, tex in ipairs(props.textures) do
					if type(tex) == "string" and tex ~= "" and tex ~= "m1a2c_blank.png" then
						copied[i] = tex
					else
						copied[i] = DEFAULT_TEXTURES[i] or DEFAULT_TEXTURES[1] or "blank.png"
					end
				end
				if #copied > 0 then
					textures = copied
				end
			end
		end
	end

	if use_mesh then
		return {
			visual = "mesh",
			mesh = mesh,
			textures = textures,
		}
	end
	return {
		visual = "upright_sprite",
		textures = {"character.png"},
	}
end

local function is_valid_tank(obj)
	if not obj or not obj.get_pos or not obj:get_pos() then
		return nil
	end
	local ent = obj:get_luaentity()
	if not ent or ent.name ~= "m1a2c_tank:tank" then
		return nil
	end
	return ent
end

local function find_available_tank(pos, owner_name, assigned_obj)
	if not m1a2c_tank then
		return nil
	end
	local assigned_ent = is_valid_tank(assigned_obj)
	if assigned_ent and not m1a2c_tank.has_gunner(assigned_ent) then
		return assigned_ent
	end

	local best_ent = nil
	local best_score = 1e9
	local objs = core.get_objects_inside_radius(pos, 42)
	for _, obj in ipairs(objs) do
		local ent = is_valid_tank(obj)
		if ent and not m1a2c_tank.has_gunner(ent) then
			local tpos = obj:get_pos()
			if tpos then
				local d = vector.distance(pos, tpos)
				if owner_name and owner_name ~= "" and ent.driver_name == owner_name then
					d = d - 100
				end
				if d < best_score then
					best_score = d
					best_ent = ent
				end
			end
		end
	end
	return best_ent
end

local function is_valid_enemy(self, obj)
	if not obj or obj == self.object then
		return false
	end
	if not obj.get_pos or not obj:get_pos() then
		return false
	end
	if obj:is_player() then
		return false
	end

	local ent = obj:get_luaentity()
	if not ent or type(ent.name) ~= "string" then
		return false
	end

	local lname = ent.name:lower()
	for _, pat in ipairs(EXCLUDED_PATTERNS) do
		if lname:find(pat, 1, true) then
			return false
		end
	end

	if ent.dead or ent._removed then
		return false
	end
	local hp = obj.get_hp and obj:get_hp() or 1
	if hp <= 0 then
		return false
	end

	local ag = obj.get_armor_groups and obj:get_armor_groups()
	if ag and (ag.immortal or 0) > 0 then
		return false
	end

	if ent.type == "monster" or ent.hostile == true or ent.is_hostile == true or ent.attack_players == true then
		return true
	end
	if ent._cmi_is_mob and ent.state == "attack" and ent.attack ~= nil then
		return true
	end
	for _, pat in ipairs(ENEMY_NAME_PATTERNS) do
		if lname:find(pat, 1, true) then
			return true
		end
	end

	return false
end

local function get_target_center(obj)
	local pos = obj:get_pos()
	if not pos then
		return nil
	end
	local y_off = 0.9
	local props = obj.get_properties and obj:get_properties()
	local cb = props and props.collisionbox
	if type(cb) == "table" and type(cb[2]) == "number" and type(cb[5]) == "number" then
		local mid = (cb[2] + cb[5]) * 0.55
		y_off = math.max(0.45, math.min(1.6, mid))
	end
	return {x = pos.x, y = pos.y + y_off, z = pos.z}
end

local function has_clear_los(origin, target_pos, tank_ent, target_obj)
	local dist = vector.distance(origin, target_pos)
	if dist < 0.5 then
		return true
	end
	local ray = core.raycast(origin, target_pos, false, false)
	for pointed in ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local hp = pointed.intersection_point or pointed.under
				if vector.distance(origin, hp) < dist - 0.85 then
					return false
				end
			end
		end
	end
	return true
end

local function find_nearest_enemy(self, origin, tank_ent)
	local best_obj = nil
	local best_dist = 1e9
	local objs = core.get_objects_inside_radius(origin, 54)
	for _, obj in ipairs(objs) do
		if is_valid_enemy(self, obj) then
			local center = get_target_center(obj)
			if center then
				local d = vector.distance(origin, center)
				if d < best_dist and has_clear_los(origin, center, tank_ent, obj) then
					best_dist = d
					best_obj = obj
				end
			end
		end
	end
	return best_obj
end

core.register_entity("spawn_player:dummy", {
	initial_properties = {
		physical = true,
		collide_with_objects = false,
		collisionbox = {-0.3, 0.0, -0.3, 0.3, 1.7, 0.3},
		visual = "mesh",
		mesh = DEFAULT_MESH,
		textures = DEFAULT_TEXTURES,
		visual_size = {x = 1, y = 1, z = 1},
		stepheight = 1.6,
		hp_max = 40,
		nametag = S("Turret Gunner"),
		nametag_color = "#7CFF8A",
		static_save = false,
	},

	owner_name = "",
	assigned_tank_obj = nil,
	mounted_tank_obj = nil,
	orig_visual_size = {x = 1, y = 1, z = 1},
	hp = 40,
	scan_timer = 0,
	walk_anim_active = false,
	mount_announced = false,
	no_ammo_warned = false,
	target_obj = nil,

	on_activate = function(self)
		self.object:set_acceleration({x = 0, y = -12, z = 0})
		self.object:set_armor_groups({fleshy = 100})
		self.orig_visual_size = {x = 1, y = 1, z = 1}
		self.object:set_hp(self.hp or 40)
		table.insert(spawn_player.active_dummies, self)
	end,

	on_deactivate = function(self)
		for i = #spawn_player.active_dummies, 1, -1 do
			if spawn_player.active_dummies[i] == self then
				table.remove(spawn_player.active_dummies, i)
			end
		end
		local tent = is_valid_tank(self.mounted_tank_obj)
		if tent and m1a2c_tank and tent.gunner_obj == self.object then
			m1a2c_tank.eject_gunner(tent, self.object)
		end
		self.mounted_tank_obj = nil
	end,

	on_punch = function(self, puncher, time_from_last_punch, tool_capabilities, dir, damage)
		if puncher and puncher:is_player() then
			local pname = puncher:get_player_name()
			if puncher:get_player_control().sneak and (self.owner_name == "" or self.owner_name == pname) then
				local tent = is_valid_tank(self.mounted_tank_obj)
				if tent and m1a2c_tank and tent.gunner_obj == self.object then
					m1a2c_tank.eject_gunner(tent, self.object)
				end
				core.chat_send_player(pname, S("Dummy gunner dismissed."))
				self.object:remove()
				return true
			end
			if pname == self.owner_name then
				-- Prevent accidental friendly fire by owner when not sneaking
				return true
			end
		end

		local dmg = damage or 0
		if dmg > 0 then
			self.hp = (self.hp or 40) - dmg
			self.object:set_hp(math.max(0, self.hp))
			if self.hp <= 0 then
				local pos = self.object:get_pos()
				local tent = is_valid_tank(self.mounted_tank_obj)
				if tent and m1a2c_tank and tent.gunner_obj == self.object then
					m1a2c_tank.eject_gunner(tent, self.object)
				end
				if pos then
					core.add_particlespawner({
						amount = 10,
						time = 0.08,
						minpos = vector.subtract(pos, 0.3),
						maxpos = vector.add(pos, 0.3),
						minvel = {x = -1.5, y = 0.5, z = -1.5},
						maxvel = {x = 1.5, y = 2.5, z = 1.5},
						minexptime = 0.3,
						maxexptime = 0.6,
						minsize = 1.5,
						maxsize = 3.0,
						texture = "m1a2c_smoke_particle.png",
					})
				end
				self.object:remove()
			end
		end
		return true
	end,

	on_step = function(self, dtime)
		local pos = self.object:get_pos()
		if not pos then
			return
		end

		local attached = self.object:get_attach()
		local mounted_tent = is_valid_tank(self.mounted_tank_obj)
		if attached and mounted_tent and m1a2c_tank and mounted_tent.gunner_obj == self.object then
			-- Mounted on the M1A2C Tank 360-degree roof top machine gun
			self.walk_anim_active = false
			self.scan_timer = self.scan_timer + dtime

			local tpos = mounted_tent.object:get_pos()
			if not tpos then
				return
			end
			local top_mg_yaw = (m1a2c_tank.get_top_mg_yaw and m1a2c_tank.get_top_mg_yaw(mounted_tent))
				or (mounted_tent.object:get_yaw() or 0)
			local mg_fwd = core.yaw_to_dir(top_mg_yaw)
			local pivot = (m1a2c_tank.get_top_mg_pivot_world and m1a2c_tank.get_top_mg_pivot_world(mounted_tent)) or tpos
			local aim_origin = {
				x = pivot.x + mg_fwd.x * 0.45,
				y = tpos.y + 3.22,
				z = pivot.z + mg_fwd.z * 0.45,
			}

			local need_rescan = (self.scan_timer >= 0.25)
			if self.target_obj and not is_valid_enemy(self, self.target_obj) then
				self.target_obj = nil
				need_rescan = true
			end
			if need_rescan then
				self.scan_timer = 0
				self.target_obj = find_nearest_enemy(self, aim_origin, mounted_tent)
			end

			if self.target_obj then
				local target_center = get_target_center(self.target_obj)
				if target_center then
					local aim_dir = vector.direction(aim_origin, target_center)
					m1a2c_tank.set_gunner_aim(mounted_tent, aim_dir)

					local hlen = math.sqrt(aim_dir.x * aim_dir.x + aim_dir.z * aim_dir.z)
					local aligned = true
					if hlen > 0.05 then
						local hdot = (mg_fwd.x * aim_dir.x + mg_fwd.z * aim_dir.z) / hlen
						aligned = (hdot >= 0.93)
					end

					if aligned then
						if (mounted_tent.bullets or 0) > 0 then
							self.no_ammo_warned = false
							local fire_dir = aim_dir
							local target_dist = vector.distance(tpos, target_center)
							if target_dist > 2.6 then
								local muzzle_pos = {
									x = pivot.x + mg_fwd.x * 1.76,
									y = tpos.y + 3.22 + aim_dir.y * 0.6,
									z = pivot.z + mg_fwd.z * 1.76,
								}
								fire_dir = vector.direction(muzzle_pos, target_center)
							end
							m1a2c_tank.fire_gunner_mg(mounted_tent, self.object, fire_dir)
						elseif not self.no_ammo_warned then
							self.no_ammo_warned = true
							if self.owner_name ~= "" and core.get_player_by_name(self.owner_name) then
								core.chat_send_player(self.owner_name, S("Turret gunner: Out of machine gun bullets!"))
							end
						end
					end
				end
			end
			return
		end

		-- If previously mounted but detached/ejected, clear stale mounted ref and resume seeking
		if self.mounted_tank_obj then
			self.mounted_tank_obj = nil
			self.target_obj = nil
			self.object:set_properties({
				physical = true,
				visual_size = self.orig_visual_size or {x = 1, y = 1, z = 1},
			})
			self.object:set_acceleration({x = 0, y = -12, z = 0})
		end

		local tank_ent = find_available_tank(pos, self.owner_name, self.assigned_tank_obj)
		if not tank_ent then
			local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
			self.object:set_velocity({x = cur_vel.x * 0.7, y = cur_vel.y, z = cur_vel.z * 0.7})
			if self.walk_anim_active then
				self.walk_anim_active = false
				self.object:set_animation({x = 0, y = 79}, 30, 0, true)
			end
			return
		end

		self.assigned_tank_obj = tank_ent.object
		local tpos = tank_ent.object:get_pos()
		if not tpos then
			return
		end

		local dx = tpos.x - pos.x
		local dz = tpos.z - pos.z
		local hdist = math.sqrt(dx * dx + dz * dz)
		local dy = math.abs(tpos.y - pos.y)

		if hdist <= 4.9 and dy <= 4.5 then
			-- Climb onto the M1A2C Tank's top turret
			self.object:set_velocity({x = 0, y = 0, z = 0})
			self.object:set_acceleration({x = 0, y = 0, z = 0})
			self.object:set_properties({physical = false})
			self.walk_anim_active = false
			if m1a2c_tank.mount_gunner(tank_ent, self.object) then
				self.mounted_tank_obj = tank_ent.object
				if not self.mount_announced and self.owner_name ~= "" and core.get_player_by_name(self.owner_name) then
					self.mount_announced = true
					core.chat_send_player(self.owner_name, S("Turret gunner: Mounted top turret and scanning for enemies."))
				end
			else
				self.object:set_properties({physical = true})
				self.object:set_acceleration({x = 0, y = -12, z = 0})
			end
			return
		end

		-- Walk smoothly toward the tank
		local move_dir = {x = dx / hdist, y = 0, z = dz / hdist}
		local cur_vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local speed = 5.6
		self.object:set_yaw(core.dir_to_yaw(move_dir))
		self.object:set_velocity({x = move_dir.x * speed, y = cur_vel.y, z = move_dir.z * speed})
		if not self.walk_anim_active then
			self.walk_anim_active = true
			self.object:set_animation({x = 168, y = 187}, 30, 0, true)
		end
	end,
})

local function find_ground_spawn_pos(center_pos, fallback_pos)
	for dy = 3, -3, -1 do
		local p = {x = center_pos.x, y = math.floor(center_pos.y + dy + 0.5), z = center_pos.z}
		local node = core.get_node_or_nil(p)
		local below = core.get_node_or_nil({x = p.x, y = p.y - 1, z = p.z})
		local above = core.get_node_or_nil({x = p.x, y = p.y + 1, z = p.z})
		local def = node and core.registered_nodes[node.name]
		local bdef = below and core.registered_nodes[below.name]
		local adef = above and core.registered_nodes[above.name]
		if def and not def.walkable and adef and not adef.walkable and bdef and bdef.walkable then
			return {x = center_pos.x, y = p.y - 0.45, z = center_pos.z}
		end
	end
	return fallback_pos
end

core.register_chatcommand("spawn_dummy", {
	description = S("Spawn an allied dummy gunner that boards an M1A2C Tank turret and shoots nearby enemies"),
	func = function(name)
		local player = core.get_player_by_name(name)
		if not player then
			return false, S("Player not found.")
		end

		local ppos = player:get_pos()
		local look = core.yaw_to_dir(player:get_look_horizontal() or 0)
		local spawn_pos
		local driving_tank = m1a2c_tank and m1a2c_tank.active_drivers and m1a2c_tank.active_drivers[name]

		if driving_tank and driving_tank.object and driving_tank.object:get_pos() then
			-- Spawn slightly beside/behind tank hull if caller is already driving so it climbs smoothly onto the turret
			local tpos = driving_tank.object:get_pos()
			local tyaw = driving_tank.object:get_yaw() or 0
			local tfwd = core.yaw_to_dir(tyaw)
			local tright = {x = tfwd.z, y = 0, z = -tfwd.x}
			local desired = {
				x = tpos.x + tright.x * 3.0 - tfwd.x * 1.2,
				y = tpos.y + 1.0,
				z = tpos.z + tright.z * 3.0 - tfwd.z * 1.2,
			}
			spawn_pos = find_ground_spawn_pos(desired, {x = desired.x, y = tpos.y + 0.5, z = desired.z})
		else
			local desired = {
				x = ppos.x + look.x * 2.5,
				y = ppos.y + 0.5,
				z = ppos.z + look.z * 2.5,
			}
			spawn_pos = find_ground_spawn_pos(desired, {x = desired.x, y = ppos.y + 0.2, z = desired.z})
		end

		local obj = core.add_entity(spawn_pos, "spawn_player:dummy")
		if not obj then
			return false
		end

		local ent = obj:get_luaentity()
		if ent then
			ent.owner_name = name
			ent.orig_visual_size = {x = 1, y = 1, z = 1}
			if driving_tank and driving_tank.object then
				ent.assigned_tank_obj = driving_tank.object
			end
			local app = build_appearance_from_player(player)
			obj:set_properties(app)
		end

		local target_tank = find_available_tank(spawn_pos, name, ent and ent.assigned_tank_obj)
		if target_tank then
			return true, S("Dummy gunner spawned! Moving to the M1A2C Tank turret.")
		end
		return true, S("Dummy gunner spawned! Waiting for a nearby M1A2C Tank.")
	end,
})

core.register_chatcommand("remove_dummies", {
	description = S("Remove all spawned dummy gunners belonging to you"),
	func = function(name)
		local count = 0
		for i = #spawn_player.active_dummies, 1, -1 do
			local ent = spawn_player.active_dummies[i]
			if ent and ent.object and ent.object:get_pos() and (ent.owner_name == name or ent.owner_name == "") then
				local tent = is_valid_tank(ent.mounted_tank_obj)
				if tent and m1a2c_tank and tent.gunner_obj == ent.object then
					m1a2c_tank.eject_gunner(tent, ent.object)
				end
				ent.object:remove()
				count = count + 1
			end
		end
		return true, S("Removed @1 dummy gunner(s).", count)
	end,
})
