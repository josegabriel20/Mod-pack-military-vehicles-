-- ztd05_vn16/weapons.lua
-- Explosive 105mm cannon projectile + Machine Gun rounds fired from the SAME main cannon barrel

local S = core.get_translator("ztd05_vn16")

local function is_shell_entity(obj)
	local ent = obj and obj.get_luaentity and obj:get_luaentity()
	return ent and ent.name == "ztd05_vn16:shell_entity"
end

-- Shared main cannon muzzle world position (used by BOTH explosive shells & machine gun!)
local function get_main_cannon_muzzle(tpos, tank_fwd, dir)
	return {
		x = tpos.x + tank_fwd.x * 5.45,
		y = tpos.y + 2.43 + dir.y * 2.2,
		z = tpos.z + tank_fwd.z * 5.45,
	}
end

core.register_entity("ztd05_vn16:shell_entity", {
	initial_properties = {
		physical = false,
		collide_with_objects = false,
		pointable = false,
		visual = "sprite",
		textures = {"ztd05_shell_item.png"},
		visual_size = {x = 0.95, y = 0.95},
		collisionbox = {-0.15, -0.15, -0.15, 0.15, 0.15, 0.15},
		glow = 14,
	},

	shooter_name = "",
	tank_ref = nil,
	age = 0,
	last_pos = nil,

	on_activate = function(self, staticdata)
		self.object:set_armor_groups({immortal = 1})
		self.last_pos = self.object:get_pos()
	end,

	on_step = function(self, dtime)
		self.age = self.age + dtime
		local pos = self.object:get_pos()
		if not pos then
			return
		end

		if self.age > 6.0 then
			self.object:remove()
			return
		end

		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0.4, z = 0},
			acceleration = {x = 0, y = 0.2, z = 0},
			expirationtime = 0.45,
			size = 3.4,
			texture = "ztd05_smoke_particle.png",
		})
		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0, z = 0},
			expirationtime = 0.16,
			size = 2.4,
			texture = "ztd05_spark_particle.png",
			glow = 14,
		})

		local sweep_from = self.last_pos or pos
		if vector.distance(sweep_from, pos) > 0.01 then
			local ray = core.raycast(sweep_from, pos, true, true)
			for pointed in ray do
				if pointed.type == "node" then
					local node = core.get_node_or_nil(pointed.under)
					local def = node and core.registered_nodes[node.name]
					if def and (def.walkable or def.liquidtype ~= "none") then
						local hit = pointed.intersection_point or pos
						local shooter = core.get_player_by_name(self.shooter_name)
						ztd05_vn16.explode(hit, shooter, self.tank_ref)
						self.object:remove()
						return
					end
				elseif pointed.type == "object" and pointed.ref then
					local obj = pointed.ref
					if obj ~= self.object and obj ~= self.tank_ref and not is_shell_entity(obj) then
						local skip = false
						if obj:is_player() and (obj:get_player_name() == self.shooter_name or (self.tank_ref and obj:get_attach() == self.tank_ref)) then
							skip = true
						end
						if not skip then
							local hit = pointed.intersection_point or pos
							local shooter = core.get_player_by_name(self.shooter_name)
							ztd05_vn16.explode(hit, shooter, self.tank_ref)
							self.object:remove()
							return
						end
					end
				end
			end
		end

		local cur_node = core.get_node_or_nil(pos)
		local cur_def = cur_node and core.registered_nodes[cur_node.name]
		if cur_def and (cur_def.walkable or cur_def.liquidtype ~= "none") then
			local shooter = core.get_player_by_name(self.shooter_name)
			ztd05_vn16.explode(self.last_pos or pos, shooter, self.tank_ref)
			self.object:remove()
			return
		end

		self.last_pos = vector.new(pos)
	end,
})

function ztd05_vn16.is_3p_aim(tank)
	return tank and not tank.scope_active and tank.chase_cam == true
end

function ztd05_vn16.get_reticle_y(tank)
	if not ztd05_vn16.is_3p_aim(tank) then
		return 0.5
	end
	return ztd05_vn16.RETICLE_Y_3P or 0.37
end

function ztd05_vn16.get_aim_dir(tank, driver)
	local dir = driver:get_look_dir()
	if not ztd05_vn16.is_3p_aim(tank) then
		return dir
	end

	local y_3p = ztd05_vn16.get_reticle_y(tank)
	local fov_mult = ztd05_vn16.CHASE_FOV_MULT or 1.18
	local v_ndc = 2.0 * (0.5 - y_3p)
	local half_vfov = math.rad(72.0 * fov_mult * 0.5)
	local k = v_ndc * math.tan(half_vfov)

	local ux = -dir.y * dir.x
	local uy = 1.0 - dir.y * dir.y
	local uz = -dir.y * dir.z
	local ulen = math.sqrt(ux * ux + uy * uy + uz * uz)
	local u_cam
	if ulen > 0.001 then
		u_cam = {x = ux / ulen, y = uy / ulen, z = uz / ulen}
	else
		local h = core.yaw_to_dir(driver:get_look_horizontal() or 0)
		u_cam = (dir.y >= 0) and {x = -h.x, y = 0, z = -h.z} or {x = h.x, y = 0, z = h.z}
	end

	return vector.normalize({
		x = dir.x + u_cam.x * k,
		y = dir.y + u_cam.y * k,
		z = dir.z + u_cam.z * k,
	})
end

function ztd05_vn16.compute_3p_aim(tank, driver)
	local tpos = tank.object:get_pos()
	if not tpos or not driver or not driver:is_player() then
		return nil
	end
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local dir = ztd05_vn16.get_aim_dir(tank, driver)
	local cam_pos = ztd05_vn16.get_camera_eye_pos(tank, driver)

	local is_cannon = (tank.active_weapon == "cannon")
	local max_range = is_cannon and 135 or 105
	local muzzle = get_main_cannon_muzzle(tpos, tank_fwd, dir)

	local cam_end = vector.add(cam_pos, vector.multiply(dir, max_range + 24))
	local aim_pt = cam_end
	local hit_sky = true
	local hit_entity = false

	local aim_ray = core.raycast(cam_pos, cam_end, true, is_cannon)
	for pointed in aim_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and (def.walkable or (is_cannon and def.liquidtype ~= "none")) then
				local pt = pointed.intersection_point or pointed.under
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.25 then
					aim_pt = pt
					hit_sky = false
					break
				end
			end
		elseif pointed.type == "object" and pointed.ref then
			local obj = pointed.ref
			if obj ~= tank.object and obj ~= driver and not (obj:is_player() and obj:get_attach() == tank.object) and not is_shell_entity(obj) then
				local pt = pointed.intersection_point or obj:get_pos() or cam_end
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.25 then
					aim_pt = pt
					hit_sky = false
					hit_entity = true
					break
				end
			end
		end
	end

	local barrel_base = {
		x = tpos.x + tank_fwd.x * 1.6,
		y = tpos.y + 2.43,
		z = tpos.z + tank_fwd.z * 1.6,
	}
	local target_dist = vector.distance(barrel_base, aim_pt)
	local blocked = false
	local marker_pos = aim_pt

	local clear_ray = core.raycast(barrel_base, aim_pt, false, false)
	for pointed in clear_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local bpt = pointed.intersection_point or pointed.under
				local bdist = vector.distance(barrel_base, bpt)
				if bdist < target_dist - 1.25 then
					blocked = true
					marker_pos = bpt
					hit_sky = false
					hit_entity = false
				end
				break
			end
		end
	end

	return {
		muzzle = muzzle,
		aim_pt = aim_pt,
		marker_pos = marker_pos,
		dist = math.floor(vector.distance(muzzle, marker_pos) + 0.5),
		hit_sky = hit_sky,
		hit_entity = hit_entity,
		blocked = blocked,
	}
end

function ztd05_vn16.fire_cannon(tank, driver)
	if not tank or not driver then
		return
	end
	if tank.cannon_cd > 0 then
		return
	end
	if tank.shells <= 0 then
		tank.cannon_cd = 0.5
		ztd05_vn16.play_sound("ztd05_click", tank.object:get_pos(), 0.7, 16)
		core.chat_send_player(driver:get_player_name(), S("Out of explosive cannon shells!"))
		return
	end

	local tpos = tank.object:get_pos()
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local dir = ztd05_vn16.get_aim_dir(tank, driver)
	local cam_pos = ztd05_vn16.get_camera_eye_pos(tank, driver)
	local muzzle = get_main_cannon_muzzle(tpos, tank_fwd, dir)

	core.add_particlespawner({
		amount = 16,
		time = 0.08,
		minpos = vector.subtract(muzzle, 0.32),
		maxpos = vector.add(muzzle, 0.32),
		minvel = vector.multiply(dir, 5),
		maxvel = vector.multiply(dir, 14),
		minexptime = 0.25,
		maxexptime = 0.55,
		minsize = 4.2,
		maxsize = 8.0,
		texture = "ztd05_explosion_particle.png",
		glow = 14,
	})
	core.add_particlespawner({
		amount = 12,
		time = 0.12,
		minpos = vector.subtract(muzzle, 0.35),
		maxpos = vector.add(muzzle, 0.35),
		minvel = {x = dir.x * 2 - 1.5, y = 0.8, z = dir.z * 2 - 1.5},
		maxvel = {x = dir.x * 6 + 1.5, y = 3.0, z = dir.z * 6 + 1.5},
		minexptime = 0.6,
		maxexptime = 1.2,
		minsize = 4.2,
		maxsize = 8.5,
		texture = "ztd05_smoke_particle.png",
	})

	tank.shells = tank.shells - 1
	tank.cannon_cd = 1.65
	ztd05_vn16.play_sound("ztd05_cannon", muzzle, 1.3, 64)

	local barrel_base = {x = tpos.x + tank_fwd.x * 1.6, y = tpos.y + 2.43, z = tpos.z + tank_fwd.z * 1.6}
	local barrel_ray = core.raycast(barrel_base, muzzle, false, false)
	for pointed in barrel_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				ztd05_vn16.explode(pointed.intersection_point or pointed.under, driver, tank.object)
				return
			end
		end
	end
	local muzzle_node = core.get_node_or_nil(muzzle)
	local muzzle_def = muzzle_node and core.registered_nodes[muzzle_node.name]
	if muzzle_def and muzzle_def.walkable then
		ztd05_vn16.explode(muzzle, driver, tank.object)
		return
	end

	local is_chase = (tank.chase_cam and not tank.scope_active)
	local aim_dist = is_chase and 158 or 140
	local aim_end = vector.add(cam_pos, vector.multiply(dir, aim_dist))
	local target_pt = aim_end
	local has_target_hit = false
	local aim_ray = core.raycast(cam_pos, aim_end, true, true)
	for pointed in aim_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and (def.walkable or def.liquidtype ~= "none") then
				local pt = pointed.intersection_point or pointed.under
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.3 then
					target_pt = pt
					has_target_hit = true
					break
				end
			end
		elseif pointed.type == "object" and pointed.ref then
			local obj = pointed.ref
			if obj ~= tank.object and obj ~= driver and not (obj:is_player() and obj:get_attach() == tank.object) and not is_shell_entity(obj) then
				local pt = pointed.intersection_point or obj:get_pos() or aim_end
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.3 then
					target_pt = pt
					has_target_hit = true
					break
				end
			end
		end
	end

	local fire_dir = dir
	if vector.dot(vector.subtract(target_pt, muzzle), dir) > 0.3 then
		fire_dir = vector.direction(muzzle, target_pt)
	end

	local shell_vel = vector.multiply(fire_dir, 58)
	if is_chase and has_target_hit then
		local dist = vector.distance(muzzle, target_pt)
		local flight_t = math.min(2.3, dist / 58)
		shell_vel.y = shell_vel.y + 0.5 * 3.8 * flight_t
	end

	local shell = core.add_entity(muzzle, "ztd05_vn16:shell_entity")
	if shell then
		local ent = shell:get_luaentity()
		ent.shooter_name = driver:get_player_name()
		ent.tank_ref = tank.object
		ent.last_pos = vector.new(muzzle)
		shell:set_velocity(shell_vel)
		shell:set_acceleration({x = 0, y = -3.8, z = 0})
		shell:set_yaw(driver:get_look_horizontal())
	end
end

-- Fires machine gun bullets directly out of the SAME main cannon barrel!
function ztd05_vn16.fire_machine_gun(tank, driver)
	if not tank or not driver then
		return
	end
	if tank.mg_cd > 0 then
		return
	end
	if tank.bullets <= 0 then
		tank.mg_cd = 0.4
		ztd05_vn16.play_sound("ztd05_click", tank.object:get_pos(), 0.7, 16)
		core.chat_send_player(driver:get_player_name(), S("Out of machine gun bullets!"))
		return
	end

	local tpos = tank.object:get_pos()
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local dir = ztd05_vn16.get_aim_dir(tank, driver)
	local dmg = 9
	local range = 105

	local cam_pos = ztd05_vn16.get_camera_eye_pos(tank, driver)
	local start_pos = vector.add(cam_pos, vector.multiply(dir, 0.25))
	local end_pos = vector.add(cam_pos, vector.multiply(dir, range))
	local visual_muzzle = get_main_cannon_muzzle(tpos, tank_fwd, dir)

	local is_chase = ztd05_vn16.is_3p_aim(tank)
	local hit_pos = end_pos

	if is_chase then
		local chase_end = vector.add(cam_pos, vector.multiply(dir, range + 24))
		local target_pt = chase_end
		local aim_ray = core.raycast(cam_pos, chase_end, true, false)
		for pointed in aim_ray do
			if pointed.type == "node" then
				local node = core.get_node_or_nil(pointed.under)
				local def = node and core.registered_nodes[node.name]
				if def and def.walkable then
					local pt = pointed.intersection_point or pointed.under
					if vector.dot(vector.subtract(pt, visual_muzzle), dir) > 0.2 then
						target_pt = pt
						break
					end
				end
			elseif pointed.type == "object" and pointed.ref then
				local obj = pointed.ref
				local skip = (obj == tank.object) or (obj == driver) or (obj:is_player() and obj:get_attach() == tank.object) or is_shell_entity(obj)
				if not skip then
					local pt = pointed.intersection_point or obj:get_pos() or chase_end
					if vector.dot(vector.subtract(pt, visual_muzzle), dir) > 0.2 then
						target_pt = pt
						break
					end
				end
			end
		end

		local muzzle_dir = vector.direction(visual_muzzle, target_pt)
		local muzzle_end = vector.add(visual_muzzle, vector.multiply(muzzle_dir, range))
		hit_pos = muzzle_end
		local ray = core.raycast(visual_muzzle, muzzle_end, true, false)
		for pointed in ray do
			if pointed.type == "node" then
				local node = core.get_node_or_nil(pointed.under)
				local def = node and core.registered_nodes[node.name]
				if def and def.walkable then
					hit_pos = pointed.intersection_point or pointed.under
					break
				end
			elseif pointed.type == "object" and pointed.ref then
				local obj = pointed.ref
				local skip = (obj == tank.object) or (obj == driver) or (obj:is_player() and obj:get_attach() == tank.object) or is_shell_entity(obj)
				if not skip then
					hit_pos = pointed.intersection_point or obj:get_pos() or muzzle_end
					if not (obj:is_player() and ztd05_vn16.is_player_protected(obj)) then
						obj:punch(driver, 1.0, {
							full_punch_interval = 0.1,
							damage_groups = {fleshy = dmg},
						}, muzzle_dir)
					end
					break
				end
			end
		end
	else
		local ray = core.raycast(start_pos, end_pos, true, false)
		for pointed in ray do
			if pointed.type == "node" then
				local node = core.get_node_or_nil(pointed.under)
				local def = node and core.registered_nodes[node.name]
				if def and def.walkable then
					hit_pos = pointed.intersection_point or pointed.under
					break
				end
			elseif pointed.type == "object" and pointed.ref then
				local obj = pointed.ref
				local skip = (obj == tank.object) or (obj == driver) or (obj:is_player() and obj:get_attach() == tank.object) or is_shell_entity(obj)
				if not skip then
					hit_pos = pointed.intersection_point or obj:get_pos() or end_pos
					if not (obj:is_player() and ztd05_vn16.is_player_protected(obj)) then
						obj:punch(driver, 1.0, {
							full_punch_interval = 0.1,
							damage_groups = {fleshy = dmg},
						}, dir)
					end
					break
				end
			end
		end
	end

	core.add_particlespawner({
		amount = 6,
		time = 0.05,
		minpos = vector.subtract(visual_muzzle, 0.15),
		maxpos = vector.add(visual_muzzle, 0.15),
		minvel = vector.multiply(dir, 2),
		maxvel = vector.multiply(dir, 6),
		minexptime = 0.08,
		maxexptime = 0.16,
		minsize = 2.6,
		maxsize = 4.4,
		texture = "ztd05_explosion_particle.png",
		glow = 14,
	})

	local traj = vector.subtract(hit_pos, visual_muzzle)
	local traj_len = vector.length(traj)
	local tdir = (traj_len > 0.05) and vector.divide(traj, traj_len) or dir
	local fly_time = math.max(0.06, math.min(0.45, traj_len / 75))

	core.add_particle({
		pos = visual_muzzle,
		velocity = vector.multiply(tdir, 75),
		expirationtime = fly_time,
		size = 2.8,
		texture = "ztd05_spark_particle.png",
		glow = 14,
	})

	local streak_max = math.min(traj_len, 28)
	if streak_max > 2.0 then
		for _, frac in ipairs({0.14, 0.34, 0.58, 0.84}) do
			core.add_particle({
				pos = vector.add(visual_muzzle, vector.multiply(tdir, streak_max * frac)),
				velocity = vector.multiply(tdir, 22),
				expirationtime = 0.11,
				size = 2.1,
				texture = "ztd05_spark_particle.png",
				glow = 14,
			})
		end
	end

	core.add_particlespawner({
		amount = 10,
		time = 0.06,
		minpos = vector.subtract(hit_pos, 0.15),
		maxpos = vector.add(hit_pos, 0.15),
		minvel = {x = -3, y = 0.5, z = -3},
		maxvel = {x = 3, y = 4, z = 3},
		minexptime = 0.18,
		maxexptime = 0.4,
		minsize = 2.2,
		maxsize = 4.2,
		texture = "ztd05_spark_particle.png",
		glow = 14,
	})
	core.add_particlespawner({
		amount = 4,
		time = 0.06,
		minpos = vector.subtract(hit_pos, 0.15),
		maxpos = vector.add(hit_pos, 0.15),
		minvel = {x = -1.2, y = 0.8, z = -1.2},
		maxvel = {x = 1.2, y = 2.5, z = 1.2},
		minexptime = 0.3,
		maxexptime = 0.6,
		minsize = 2.5,
		maxsize = 4.5,
		texture = "ztd05_smoke_particle.png",
	})

	tank.bullets = tank.bullets - 1
	tank.mg_cd = 0.10
	ztd05_vn16.play_sound("ztd05_mg", visual_muzzle, 0.85, 48)
end
