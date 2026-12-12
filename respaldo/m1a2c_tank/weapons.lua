-- m1a2c_tank/weapons.lua
-- Explosive 120mm cannon projectile + Crosshair-aligned Raycast Coaxial & Top Machine Guns

local S = core.get_translator("m1a2c_tank")

local function is_shell_entity(obj)
	local ent = obj and obj.get_luaentity and obj:get_luaentity()
	return ent and ent.name == "m1a2c_tank:shell_entity"
end

-- Explosive Tank Shell Entity (physical = false so it NEVER bounces off stone; explodes cleanly via raycast sweep)
core.register_entity("m1a2c_tank:shell_entity", {
	initial_properties = {
		physical = false,
		collide_with_objects = false,
		pointable = false,
		visual = "sprite",
		textures = {"m1a2c_shell_item.png"},
		visual_size = {x = 1.05, y = 1.05},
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

		-- Despawn after 6 seconds if flying into sky
		if self.age > 6.0 then
			self.object:remove()
			return
		end

		-- Smoke + fire spark trail (clearly visible in 1st and 3rd person)
		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0.4, z = 0},
			acceleration = {x = 0, y = 0.2, z = 0},
			expirationtime = 0.45,
			size = 3.6,
			texture = "m1a2c_smoke_particle.png",
		})
		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0, z = 0},
			expirationtime = 0.16,
			size = 2.6,
			texture = "m1a2c_spark_particle.png",
			glow = 14,
		})

		-- Raycast sweep between last_pos and current pos so shells NEVER bounce or tunnel through stone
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
						m1a2c_tank.explode(hit, shooter, self.tank_ref)
						self.object:remove()
						return
					end
				elseif pointed.type == "object" and pointed.ref then
					local obj = pointed.ref
					if obj ~= self.object and obj ~= self.tank_ref and not is_shell_entity(obj) then
						local skip = false
						if obj:is_player() and obj:get_player_name() == self.shooter_name then
							skip = true
						end
						if not skip then
							local hit = pointed.intersection_point or pos
							local shooter = core.get_player_by_name(self.shooter_name)
							m1a2c_tank.explode(hit, shooter, self.tank_ref)
							self.object:remove()
							return
						end
					end
				end
			end
		end

		-- Direct containment check in case shell entered a walkable block (e.g. stone)
		local cur_node = core.get_node_or_nil(pos)
		local cur_def = cur_node and core.registered_nodes[cur_node.name]
		if cur_def and (cur_def.walkable or cur_def.liquidtype ~= "none") then
			local shooter = core.get_player_by_name(self.shooter_name)
			m1a2c_tank.explode(self.last_pos or pos, shooter, self.tank_ref)
			self.object:remove()
			return
		end

		self.last_pos = vector.new(pos)
	end,
})

-- Returns true whenever active reticle is in raised 3rd-person aim mode (Far Chase 3P or Top MG 3P)
function m1a2c_tank.is_3p_aim(tank)
	if not tank or tank.scope_active then
		return false
	end
	if tank.seat_mode == "inside" then
		return tank.chase_cam == true
	end
	return tank.seat_mode == "top_mg"
end

-- Computes exact 3D aim ray direction: unchanged look_dir in 1st person, perspective-adjusted ray for raised 3P reticle
function m1a2c_tank.get_aim_dir(tank, driver)
	local dir = driver:get_look_dir()
	if not m1a2c_tank.is_3p_aim(tank) then
		return dir
	end

	local is_top = (tank.seat_mode == "top_mg")
	local y_3p = is_top and (m1a2c_tank.RETICLE_Y_TOP_MG or 0.30) or (m1a2c_tank.RETICLE_Y_3P or 0.37)
	local fov_mult = is_top and (m1a2c_tank.TOP_MG_FOV_MULT or 1.38) or (m1a2c_tank.CHASE_FOV_MULT or 1.18)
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

-- Shared 3rd-person aiming solver (computes exact crosshair impact point + barrel obstruction check)
function m1a2c_tank.compute_3p_aim(tank, driver)
	local tpos = tank.object:get_pos()
	if not tpos or not driver or not driver:is_player() then
		return nil
	end
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local tank_right = {x = tank_fwd.z, y = 0, z = -tank_fwd.x}
	local dir = m1a2c_tank.get_aim_dir(tank, driver)
	local cam_pos = m1a2c_tank.get_camera_eye_pos(tank, driver)

	local is_top = (tank.seat_mode == "top_mg")
	local is_cannon = (tank.seat_mode == "inside" and tank.active_weapon == "cannon")
	local max_range = is_cannon and 135 or (is_top and 110 or 100)
	local muzzle
	if is_top then
		muzzle = {
			x = tpos.x + tank_fwd.x * 2.15,
			y = tpos.y + 3.25 + dir.y * 0.6,
			z = tpos.z + tank_fwd.z * 2.15,
		}
	elseif is_cannon then
		muzzle = {
			x = tpos.x + tank_fwd.x * 5.75,
			y = tpos.y + 2.25 + dir.y * 2.4,
			z = tpos.z + tank_fwd.z * 5.75,
		}
	else
		muzzle = {
			x = tpos.x + tank_fwd.x * 3.45 + tank_right.x * 0.52,
			y = tpos.y + 2.25 + dir.y * 1.4,
			z = tpos.z + tank_fwd.z * 3.45 + tank_right.z * 0.52,
		}
	end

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
			if obj ~= tank.object and obj ~= driver and not is_shell_entity(obj) then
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

	-- Verify the barrel has a clear line of fire toward aim_pt
	local barrel_base = is_top and {
		x = tpos.x + tank_fwd.x * 0.6,
		y = tpos.y + 3.25,
		z = tpos.z + tank_fwd.z * 0.6,
	} or {
		x = tpos.x + tank_fwd.x * 1.8,
		y = tpos.y + 2.25,
		z = tpos.z + tank_fwd.z * 1.8,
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

function m1a2c_tank.fire_cannon(tank, driver)
	if not tank or not driver then
		return
	end
	if tank.cannon_cd > 0 then
		return
	end
	if tank.shells <= 0 then
		tank.cannon_cd = 0.5
		m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.7, 16)
		core.chat_send_player(driver:get_player_name(), S("Out of explosive tank shells!"))
		return
	end

	local tpos = tank.object:get_pos()
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local dir = m1a2c_tank.get_aim_dir(tank, driver)
	local cam_pos = m1a2c_tank.get_camera_eye_pos(tank, driver)

	local muzzle = {
		x = tpos.x + tank_fwd.x * 5.75,
		y = tpos.y + 2.25 + dir.y * 2.4,
		z = tpos.z + tank_fwd.z * 5.75,
	}

	-- Muzzle blast particles + smoke plume (clearly visible in 1st and 3rd person cameras)
	core.add_particlespawner({
		amount = 18,
		time = 0.08,
		minpos = vector.subtract(muzzle, 0.35),
		maxpos = vector.add(muzzle, 0.35),
		minvel = vector.multiply(dir, 5),
		maxvel = vector.multiply(dir, 14),
		minexptime = 0.25,
		maxexptime = 0.55,
		minsize = 4.5,
		maxsize = 8.5,
		texture = "m1a2c_explosion_particle.png",
		glow = 14,
	})
	core.add_particlespawner({
		amount = 12,
		time = 0.12,
		minpos = vector.subtract(muzzle, 0.4),
		maxpos = vector.add(muzzle, 0.4),
		minvel = {x = dir.x * 2 - 1.5, y = 0.8, z = dir.z * 2 - 1.5},
		maxvel = {x = dir.x * 6 + 1.5, y = 3.2, z = dir.z * 6 + 1.5},
		minexptime = 0.6,
		maxexptime = 1.2,
		minsize = 4.5,
		maxsize = 9.0,
		texture = "m1a2c_smoke_particle.png",
	})

	tank.shells = tank.shells - 1
	tank.cannon_cd = 1.75
	m1a2c_tank.play_sound("m1a2c_cannon", muzzle, 1.3, 64)

	-- Check if cannon barrel is pressed directly against a stone/solid wall
	local barrel_base = {x = tpos.x + tank_fwd.x * 1.8, y = tpos.y + 2.25, z = tpos.z + tank_fwd.z * 1.8}
	local barrel_ray = core.raycast(barrel_base, muzzle, false, false)
	for pointed in barrel_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				m1a2c_tank.explode(pointed.intersection_point or pointed.under, driver, tank.object)
				return
			end
		end
	end
	local muzzle_node = core.get_node_or_nil(muzzle)
	local muzzle_def = muzzle_node and core.registered_nodes[muzzle_node.name]
	if muzzle_def and muzzle_def.walkable then
		m1a2c_tank.explode(muzzle, driver, tank.object)
		return
	end

	-- Find exact crosshair aim target ahead of the cannon muzzle
	local is_chase = (tank.seat_mode == "inside" and tank.chase_cam and not tank.scope_active)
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
			if obj ~= tank.object and obj ~= driver and not is_shell_entity(obj) then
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
		-- Compensate gravity drop in 3rd-person chase mode so shells land dead-center on reticle
		local dist = vector.distance(muzzle, target_pt)
		local flight_t = math.min(2.3, dist / 58)
		shell_vel.y = shell_vel.y + 0.5 * 3.8 * flight_t
	end

	local shell = core.add_entity(muzzle, "m1a2c_tank:shell_entity")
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

-- Raycast Machine Gun (used for BOTH coaxial MG and top .50 cal MG)
function m1a2c_tank.fire_machine_gun(tank, driver, mg_type)
	if not tank or not driver then
		return
	end
	if tank.mg_cd > 0 then
		return
	end
	if tank.bullets <= 0 then
		tank.mg_cd = 0.4
		m1a2c_tank.play_sound("m1a2c_click", tank.object:get_pos(), 0.7, 16)
		core.chat_send_player(driver:get_player_name(), S("Out of machine gun bullets!"))
		return
	end

	local tpos = tank.object:get_pos()
	local tank_fwd = core.yaw_to_dir(tank.object:get_yaw() or 0)
	local tank_right = {x = tank_fwd.z, y = 0, z = -tank_fwd.x}
	local dir = m1a2c_tank.get_aim_dir(tank, driver)
	local is_top = (mg_type == "top")
	local dmg = is_top and 12 or 8
	local range = is_top and 110 or 100

	-- Exact camera sightline origin so bullets always hit dead-center on the crosshair
	local cam_pos = m1a2c_tank.get_camera_eye_pos(tank, driver)
	local start_pos = vector.add(cam_pos, vector.multiply(dir, 0.25))
	local end_pos = vector.add(cam_pos, vector.multiply(dir, range))

	local visual_muzzle
	if is_top then
		visual_muzzle = {
			x = tpos.x + tank_fwd.x * 2.15,
			y = tpos.y + 3.25 + dir.y * 0.6,
			z = tpos.z + tank_fwd.z * 2.15,
		}
	else
		visual_muzzle = {
			x = tpos.x + tank_fwd.x * 3.45 + tank_right.x * 0.52,
			y = tpos.y + 2.25 + dir.y * 1.4,
			z = tpos.z + tank_fwd.z * 3.45 + tank_right.z * 0.52,
		}
	end

	local is_chase = m1a2c_tank.is_3p_aim(tank)
	local hit_pos = end_pos

	if is_chase then
		-- In 3rd-person chase mode: find crosshair target, then fire from muzzle toward that target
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
				local skip = (obj == tank.object) or (obj == driver) or is_shell_entity(obj)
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
				local skip = (obj == tank.object) or (obj == driver) or is_shell_entity(obj)
				if not skip then
					hit_pos = pointed.intersection_point or obj:get_pos() or muzzle_end
					if not (obj:is_player() and m1a2c_tank.is_player_protected(obj)) then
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
				local skip = (obj == tank.object) or (obj == driver) or is_shell_entity(obj)
				if not skip then
					hit_pos = pointed.intersection_point or obj:get_pos() or end_pos
					if not (obj:is_player() and m1a2c_tank.is_player_protected(obj)) then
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

	-- Muzzle flash + visible tracer streak (seen clearly in 1st person, 3rd person, and by other players)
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
		texture = "m1a2c_explosion_particle.png",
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
		texture = "m1a2c_spark_particle.png",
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
				texture = "m1a2c_spark_particle.png",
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
		texture = "m1a2c_spark_particle.png",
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
		texture = "m1a2c_smoke_particle.png",
	})

	tank.bullets = tank.bullets - 1
	tank.mg_cd = is_top and 0.10 or 0.11
	m1a2c_tank.play_sound("m1a2c_mg", visual_muzzle, 0.85, 48)
end
