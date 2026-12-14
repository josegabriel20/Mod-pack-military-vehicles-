-- stryker/weapons.lua
-- Stryker CROWS RWS 360 turret kinematics, muzzle transforms, aim math, .50 cal MG, and 40mm grenade launcher

local S = core.get_translator("stryker")

-- Local 3D hierarchy constants matching stryker.glb (1:1 meters at visual_size = {10, 10, 10})
stryker.BONE_POS = {
	hull = {x = 0.00, y = 0.00, z = 0.00},
	turret = {x = 0.00, y = 2.25, z = 0.25},
	gun = {x = 0.00, y = 0.38, z = 0.00},
	muzzle_mg = {x = -0.08, y = 0.04, z = 1.50},
	muzzle_gl = {x = 0.26, y = 0.02, z = 0.98},
	seat_driver = {x = -0.45, y = 1.05, z = 1.65},
	seat_gunner = {x = 0.00, y = 1.30, z = 0.25},
	passengers = {
		{x = -0.75, y = 1.15, z = -0.55},
		{x =  0.75, y = 1.15, z = -0.55},
		{x = -0.75, y = 1.15, z = -1.10},
		{x =  0.75, y = 1.15, z = -1.10},
		{x = -0.75, y = 1.15, z = -1.65},
		{x =  0.75, y = 1.15, z = -1.65},
		{x = -0.75, y = 1.15, z = -2.20},
		{x =  0.75, y = 1.15, z = -2.20},
		{x =  0.00, y = 1.15, z = -2.55},
	},
}

function stryker.get_gl_mode(veh)
	return (veh and veh.gl_mode == "smoke") and "smoke" or "hedp"
end

function stryker.toggle_grenade_mode(veh, player)
	if not veh or not player or stryker.get_actor_role(veh, player) ~= "gunner" then
		return
	end
	veh.gl_mode = (stryker.get_gl_mode(veh) == "smoke") and "hedp" or "smoke"
	stryker.play_sound("stryker_click", veh.object:get_pos(), 0.8, 16)
	if stryker.update_hud then
		stryker.update_hud(veh, player)
	end
end

function stryker.spawn_smoke_cloud(pos)
	if not pos then
		return
	end
	local origin = vector.new(pos)
	stryker.play_sound("stryker_click", origin, 0.9, 28)

	-- Burst waves over 16 seconds to create a dense tactical smoke screen
	for wave = 0, 7 do
		core.after(wave * 2.0, function()
			core.add_particlespawner({
				amount = 28,
				time = 2.0,
				minpos = {x = origin.x - 1.6, y = origin.y + 0.1, z = origin.z - 1.6},
				maxpos = {x = origin.x + 1.6, y = origin.y + 1.2, z = origin.z + 1.6},
				minvel = {x = -0.85, y = 0.35, z = -0.85},
				maxvel = {x = 0.85, y = 1.35, z = 0.85},
				minacc = {x = -0.1, y = 0.05, z = -0.1},
				maxacc = {x = 0.1, y = 0.25, z = 0.1},
				minexptime = 2.8,
				maxexptime = 4.5,
				minsize = 6.5,
				maxsize = 11.5,
				texture = "stryker_smoke_particle.png",
			})
		end)
	end
end

local function is_grenade_entity(obj)
	local ent = obj and obj.get_luaentity and obj:get_luaentity()
	return ent and ent.name == "stryker:grenade_entity"
end

local function detonate_grenade_at(ent, hit_pt)
	if not hit_pt then
		return
	end
	if ent.is_smoke then
		if stryker.spawn_smoke_cloud then
			stryker.spawn_smoke_cloud(hit_pt)
		end
	else
		local shooter = core.get_player_by_name(ent.shooter_name)
		stryker.explode(hit_pt, shooter, ent.veh_ref, 3.6, 6.8, 55)
	end
end

-- 40mm HEDP / Smoke Grenade Entity (arcing projectile with clean raycast impact sweep)
core.register_entity("stryker:grenade_entity", {
	initial_properties = {
		physical = false,
		collide_with_objects = false,
		pointable = false,
		visual = "sprite",
		textures = {"stryker_grenade.png"},
		visual_size = {x = 0.72, y = 0.72},
		collisionbox = {-0.12, -0.12, -0.12, 0.12, 0.12, 0.12},
		glow = 12,
	},

	shooter_name = "",
	veh_ref = nil,
	is_smoke = false,
	age = 0,
	last_pos = nil,

	on_activate = function(self)
		self.object:set_armor_groups({immortal = 1})
		self.last_pos = self.object:get_pos()
	end,

	on_step = function(self, dtime)
		self.age = self.age + dtime
		local pos = self.object:get_pos()
		if not pos then
			return
		end
		if self.age > 5.0 then
			self.object:remove()
			return
		end

		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0.25, z = 0},
			expirationtime = 0.35,
			size = 2.4,
			texture = "stryker_smoke_particle.png",
		})
		core.add_particle({
			pos = pos,
			velocity = {x = 0, y = 0, z = 0},
			expirationtime = 0.12,
			size = 1.8,
			texture = "stryker_spark_particle.png",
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
						detonate_grenade_at(self, hit)
						self.object:remove()
						return
					end
				elseif pointed.type == "object" and pointed.ref then
					local obj = pointed.ref
					if obj ~= self.object and obj ~= self.veh_ref and not is_grenade_entity(obj) then
						local skip = false
						if obj:is_player() then
							if obj:get_player_name() == self.shooter_name or stryker.is_player_protected(obj) then
								skip = true
							end
						end
						if not skip then
							local hit = pointed.intersection_point or pos
							detonate_grenade_at(self, hit)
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
			detonate_grenade_at(self, self.last_pos or pos)
			self.object:remove()
			return
		end

		self.last_pos = vector.new(pos)
	end,
})

function stryker.get_actor_role(veh, actor)
	if not veh or not actor then
		return nil, nil
	end
	if not (actor.is_player and actor:is_player()) then
		return nil, nil
	end
	local pname = actor:get_player_name()
	if veh.driver_name == pname then
		return "driver", 0
	elseif veh.gunner_name == pname then
		return "gunner", 0
	elseif veh.passengers then
		for idx = 1, stryker.MAX_PASSENGERS do
			if veh.passengers[idx] == pname then
				return "passenger", idx
			end
		end
	end
	return nil, nil
end

local function is_vehicle_or_crew(veh, obj)
	if not obj or not veh then
		return false
	end
	if obj == veh.object or is_grenade_entity(obj) then
		return true
	end
	if obj:is_player() then
		local pname = obj:get_player_name()
		if veh.driver_name == pname or veh.gunner_name == pname then
			return true
		end
		if veh.passengers then
			for idx = 1, stryker.MAX_PASSENGERS do
				if veh.passengers[idx] == pname then
					return true
				end
			end
		end
	end
	return false
end

function stryker.get_turret_world_yaw(veh)
	if veh and veh.turret_yaw ~= nil then
		return veh.turret_yaw
	end
	return (veh and veh.object and veh.object:get_yaw()) or 0
end

function stryker.get_gun_pitch(veh)
	return (veh and veh.gun_pitch) or 0
end

-- Transform a point from Hull-local coords into World coords using hull yaw
function stryker.hull_local_to_world(veh, local_pos)
	local tpos = veh.object:get_pos()
	local yaw = veh.object:get_yaw() or 0
	local fwd = core.yaw_to_dir(yaw)
	local right = {x = fwd.z, y = 0, z = -fwd.x}
	return {
		x = tpos.x + right.x * local_pos.x + fwd.x * local_pos.z,
		y = tpos.y + local_pos.y,
		z = tpos.z + right.z * local_pos.x + fwd.z * local_pos.z,
	}
end

-- Compute exact world-space position of CROWS muzzle_mg or muzzle_gl along rotated turret(yaw) & gun(pitch)
-- stryker.glb is oriented so that after Luanti CGLTFMeshFileLoader (p.X, p.Y, -p.Z),
-- local bone & mesh coords match Luanti entity space (+X right, +Y up, +Z forward).
function stryker.get_muzzle_world_pos(veh, which)
	local tpos = veh.object:get_pos()
	if not tpos then
		return nil
	end
	local hull_yaw = veh.object:get_yaw() or 0
	local hull_fwd = core.yaw_to_dir(hull_yaw)
	local hull_right = {x = hull_fwd.z, y = 0, z = -hull_fwd.x}

	-- 1) Turret base pivot in world space (rotated by hull yaw)
	local tp = stryker.BONE_POS.turret
	local turret_world = {
		x = tpos.x + hull_right.x * tp.x + hull_fwd.x * tp.z,
		y = tpos.y + tp.y,
		z = tpos.z + hull_right.z * tp.x + hull_fwd.z * tp.z,
	}

	-- 2) Gun trunnion pivot in world space (rotated by turret world yaw)
	local tyaw = stryker.get_turret_world_yaw(veh)
	local t_fwd = core.yaw_to_dir(tyaw)
	local t_right = {x = t_fwd.z, y = 0, z = -t_fwd.x}

	local gp = stryker.BONE_POS.gun
	local trunnion_world = {
		x = turret_world.x + t_right.x * gp.x + t_fwd.x * gp.z,
		y = turret_world.y + gp.y,
		z = turret_world.z + t_right.z * gp.x + t_fwd.z * gp.z,
	}

	-- 3) Local muzzle offset relative to gun (Luanti local: +X right, +Y up, +Z forward)
	local mp = (which == "gl") and stryker.BONE_POS.muzzle_gl or stryker.BONE_POS.muzzle_mg
	local lx = mp.x
	local ly = mp.y
	local lz = mp.z

	-- 4) Apply gun elevation pitch around local X axis (pitch > 0 elevates +Z toward +Y)
	local pitch = stryker.get_gun_pitch(veh)
	local cp = math.cos(pitch)
	local sp = math.sin(pitch)
	local pitched_y = ly * cp + lz * sp
	local pitched_z = -ly * sp + lz * cp

	-- 5) Rotate pitched offset into world space using turret yaw basis (t_right, +Y, t_fwd)
	return {
		x = trunnion_world.x + t_right.x * lx + t_fwd.x * pitched_z,
		y = trunnion_world.y + pitched_y,
		z = trunnion_world.z + t_right.z * lx + t_fwd.z * pitched_z,
	}
end

-- World-space aiming & camera origin helpers (matching M1A2C 1P & Far Chase logic)
function stryker.is_3p_aim(veh, actor)
	if not veh or not actor then
		return false
	end
	local role = stryker.get_actor_role(veh, actor)
	if role ~= "gunner" then
		return false
	end
	if veh.gunner_scope_active then
		return false
	end
	return veh.gunner_chase_cam == true
end

function stryker.get_reticle_y(veh, actor)
	if not stryker.is_3p_aim(veh, actor) then
		return 0.5
	end
	return stryker.RETICLE_Y_3P or 0.37
end

function stryker.get_camera_eye_pos(veh, actor)
	local tpos = veh.object:get_pos()
	if not tpos or not actor then
		return tpos
	end
	local role, p_idx = stryker.get_actor_role(veh, actor)
	local look_yaw = (actor.is_player and actor:is_player()) and (actor:get_look_horizontal() or stryker.get_turret_world_yaw(veh)) or (veh.object:get_yaw() or 0)
	local look_horiz = core.yaw_to_dir(look_yaw)
	local props = actor.get_properties and actor:get_properties()
	local eye_h = (props and props.eye_height) or 1.47

	if role == "gunner" then
		local seat_w = stryker.hull_local_to_world(veh, stryker.BONE_POS.seat_gunner)
		if veh.gunner_chase_cam and not veh.gunner_scope_active then
			local back, up = stryker.get_chase_offsets(veh, "gunner")
			return {
				x = seat_w.x - look_horiz.x * back,
				y = seat_w.y + eye_h + up,
				z = seat_w.z - look_horiz.z * back,
			}
		else
			-- 1P CROWS remote camera optic elevated above RWS turret & antennas (clears hull in 360°)
			local oz = veh.gunner_scope_active and 1.40 or 1.20
			local oy = 2.00
			return {
				x = seat_w.x + look_horiz.x * oz,
				y = seat_w.y + eye_h + oy,
				z = seat_w.z + look_horiz.z * oz,
			}
		end
	elseif role == "passenger" then
		local bp = stryker.BONE_POS.passengers[p_idx or 1] or stryker.BONE_POS.passengers[1]
		local seat_w = stryker.hull_local_to_world(veh, bp)
		local back, up = stryker.get_chase_offsets(veh, "passenger", actor.get_player_name and actor:get_player_name())
		return {
			x = seat_w.x - look_horiz.x * back,
			y = seat_w.y + eye_h + up,
			z = seat_w.z - look_horiz.z * back,
		}
	else
		-- Driver
		local seat_w = stryker.hull_local_to_world(veh, stryker.BONE_POS.seat_driver)
		if veh.driver_chase_cam then
			local back, up = stryker.get_chase_offsets(veh, "driver")
			return {
				x = seat_w.x - look_horiz.x * back,
				y = seat_w.y + eye_h + up,
				z = seat_w.z - look_horiz.z * back,
			}
		else
			local oz = veh.driver_1p_z or stryker.DRIVER_1P_Z_DEFAULT
			local oy = veh.driver_1p_y or stryker.DRIVER_1P_Y_DEFAULT
			return {
				x = seat_w.x + look_horiz.x * oz,
				y = seat_w.y + eye_h + oy,
				z = seat_w.z + look_horiz.z * oz,
			}
		end
	end
end

function stryker.get_aim_dir(veh, actor)
	local dir = actor:get_look_dir()
	if not stryker.is_3p_aim(veh, actor) then
		return dir
	end
	local y_3p = stryker.get_reticle_y(veh, actor)
	local fov_mult = stryker.CHASE_FOV_MULT or 1.18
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
		local h = core.yaw_to_dir(actor:get_look_horizontal() or 0)
		u_cam = (dir.y >= 0) and {x = -h.x, y = 0, z = -h.z} or {x = h.x, y = 0, z = h.z}
	end

	return vector.normalize({
		x = dir.x + u_cam.x * k,
		y = dir.y + u_cam.y * k,
		z = dir.z + u_cam.z * k,
	})
end

function stryker.compute_3p_aim(veh, actor)
	local tpos = veh.object:get_pos()
	if not tpos or not actor or not actor:is_player() then
		return nil
	end
	local is_gl = (veh.gunner_weapon == "gl")
	local max_range = is_gl and 95 or 115
	local muzzle = stryker.get_muzzle_world_pos(veh, is_gl and "gl" or "mg") or tpos
	local cam_pos = stryker.get_camera_eye_pos(veh, actor)
	local dir = stryker.get_aim_dir(veh, actor)

	local cam_end = vector.add(cam_pos, vector.multiply(dir, max_range + 22))
	local aim_pt = cam_end
	local hit_sky = true
	local hit_entity = false

	local aim_ray = core.raycast(cam_pos, cam_end, true, is_gl)
	for pointed in aim_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and (def.walkable or (is_gl and def.liquidtype ~= "none")) then
				local pt = pointed.intersection_point or pointed.under
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.25 then
					aim_pt = pt
					hit_sky = false
					break
				end
			end
		elseif pointed.type == "object" and pointed.ref then
			local obj = pointed.ref
			if not is_vehicle_or_crew(veh, obj) then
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

	local trunnion_base = stryker.hull_local_to_world(veh, {
		x = stryker.BONE_POS.turret.x,
		y = stryker.BONE_POS.turret.y + stryker.BONE_POS.gun.y,
		z = stryker.BONE_POS.turret.z,
	})
	local target_dist = vector.distance(trunnion_base, aim_pt)
	local blocked = false
	local marker_pos = aim_pt

	local clear_ray = core.raycast(trunnion_base, aim_pt, false, false)
	for pointed in clear_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local bpt = pointed.intersection_point or pointed.under
				if vector.distance(trunnion_base, bpt) < target_dist - 1.1 then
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

-- Fire 40mm Automatic Grenade Launcher from gun->muzzle_gl (HEDP or SMOKE)
function stryker.fire_gl(veh, shooter)
	if not veh or not shooter or stryker.get_actor_role(veh, shooter) ~= "gunner" then
		return
	end
	if veh.gl_cd > 0 then
		return
	end
	if veh.grenades <= 0 then
		veh.gl_cd = 0.45
		stryker.play_sound("stryker_click", veh.object:get_pos(), 0.7, 16)
		core.chat_send_player(shooter:get_player_name(), S("Out of 40mm explosive grenades!"))
		return
	end

	local muzzle = stryker.get_muzzle_world_pos(veh, "gl") or veh.object:get_pos()
	local dir = stryker.get_aim_dir(veh, shooter)
	local cam_pos = stryker.get_camera_eye_pos(veh, shooter)
	local smoke_mode = (stryker.get_gl_mode(veh) == "smoke")

	-- Muzzle flash + smoke at muzzle_gl
	core.add_particlespawner({
		amount = 12,
		time = 0.06,
		minpos = vector.subtract(muzzle, 0.2),
		maxpos = vector.add(muzzle, 0.2),
		minvel = vector.multiply(dir, 4),
		maxvel = vector.multiply(dir, 10),
		minexptime = 0.16,
		maxexptime = 0.35,
		minsize = 2.8,
		maxsize = 5.4,
		texture = "stryker_explosion_particle.png",
		glow = 14,
	})
	core.add_particlespawner({
		amount = 8,
		time = 0.08,
		minpos = vector.subtract(muzzle, 0.2),
		maxpos = vector.add(muzzle, 0.2),
		minvel = {x = dir.x * 1.5 - 1, y = 0.5, z = dir.z * 1.5 - 1},
		maxvel = {x = dir.x * 4 + 1, y = 2.2, z = dir.z * 4 + 1},
		minexptime = 0.4,
		maxexptime = 0.9,
		minsize = 2.8,
		maxsize = 5.5,
		texture = "stryker_smoke_particle.png",
	})

	veh.grenades = veh.grenades - 1
	veh.gl_cd = 0.85
	stryker.play_sound("stryker_gl", muzzle, 1.1, 56)

	local muzzle_node = core.get_node_or_nil(muzzle)
	local muzzle_def = muzzle_node and core.registered_nodes[muzzle_node.name]
	if muzzle_def and muzzle_def.walkable then
		if smoke_mode and stryker.spawn_smoke_cloud then
			stryker.spawn_smoke_cloud(muzzle)
		else
			stryker.explode(muzzle, shooter, veh.object, 3.6, 6.8, 55)
		end
		return
	end

	local is_chase = stryker.is_3p_aim(veh, shooter)
	local aim_end = vector.add(cam_pos, vector.multiply(dir, is_chase and 120 or 105))
	local target_pt = aim_end
	local has_hit = false
	local aim_ray = core.raycast(cam_pos, aim_end, true, true)
	for pointed in aim_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and (def.walkable or def.liquidtype ~= "none") then
				local pt = pointed.intersection_point or pointed.under
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.25 then
					target_pt = pt
					has_hit = true
					break
				end
			end
		elseif pointed.type == "object" and pointed.ref then
			local obj = pointed.ref
			if not is_vehicle_or_crew(veh, obj) then
				local pt = pointed.intersection_point or obj:get_pos() or aim_end
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.25 then
					target_pt = pt
					has_hit = true
					break
				end
			end
		end
	end

	local fire_dir = dir
	if vector.dot(vector.subtract(target_pt, muzzle), dir) > 0.25 then
		fire_dir = vector.direction(muzzle, target_pt)
	end

	local proj_speed = 46
	local vel = vector.multiply(fire_dir, proj_speed)
	if has_hit then
		local dist = vector.distance(muzzle, target_pt)
		local flight_t = math.min(2.2, dist / proj_speed)
		vel.y = vel.y + 0.5 * 5.2 * flight_t
	end

	local gren = core.add_entity(muzzle, "stryker:grenade_entity")
	if gren then
		local ent = gren:get_luaentity()
		ent.shooter_name = shooter:get_player_name()
		ent.veh_ref = veh.object
		ent.is_smoke = smoke_mode
		ent.last_pos = vector.new(muzzle)
		if smoke_mode then
			gren:set_properties({textures = {"stryker_smoke_grenade.png"}, visual_size = {x = 0.55, y = 0.55}})
		end
		gren:set_velocity(vel)
		gren:set_acceleration({x = 0, y = -5.2, z = 0})
		gren:set_yaw(shooter:get_look_horizontal() or stryker.get_turret_world_yaw(veh))
	end
end

-- Fire .50 Cal Heavy Machine Gun from gun->muzzle_mg
function stryker.fire_mg(veh, shooter)
	if not veh or not shooter or stryker.get_actor_role(veh, shooter) ~= "gunner" then
		return false
	end
	if veh.mg_cd > 0 then
		return false
	end
	if veh.bullets <= 0 then
		veh.mg_cd = 0.4
		stryker.play_sound("stryker_click", veh.object:get_pos(), 0.7, 16)
		core.chat_send_player(shooter:get_player_name(), S("Out of .50 cal machine gun bullets!"))
		return false
	end

	local muzzle = stryker.get_muzzle_world_pos(veh, "mg") or veh.object:get_pos()
	local dir = stryker.get_aim_dir(veh, shooter)
	local cam_pos = stryker.get_camera_eye_pos(veh, shooter)
	local range = 115
	local dmg = 11
	local is_chase = stryker.is_3p_aim(veh, shooter)
	local hit_pos = vector.add(cam_pos, vector.multiply(dir, range))

	local chase_end = vector.add(cam_pos, vector.multiply(dir, range + 22))
	local target_pt = chase_end
	local aim_ray = core.raycast(cam_pos, chase_end, true, false)
	for pointed in aim_ray do
		if pointed.type == "node" then
			local node = core.get_node_or_nil(pointed.under)
			local def = node and core.registered_nodes[node.name]
			if def and def.walkable then
				local pt = pointed.intersection_point or pointed.under
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.2 then
					target_pt = pt
					break
				end
			end
		elseif pointed.type == "object" and pointed.ref then
			local obj = pointed.ref
			if not is_vehicle_or_crew(veh, obj) then
				local pt = pointed.intersection_point or obj:get_pos() or chase_end
				if vector.dot(vector.subtract(pt, muzzle), dir) > 0.2 then
					target_pt = pt
					break
				end
			end
		end
	end

	local muzzle_dir = vector.direction(muzzle, target_pt)
	local muzzle_end = vector.add(muzzle, vector.multiply(muzzle_dir, range))
	hit_pos = muzzle_end
	local ray = core.raycast(muzzle, muzzle_end, true, false)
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
			if not is_vehicle_or_crew(veh, obj) then
				hit_pos = pointed.intersection_point or obj:get_pos() or muzzle_end
				if not (obj:is_player() and stryker.is_player_protected(obj)) then
					obj:punch(shooter, 1.0, {
						full_punch_interval = 0.1,
						damage_groups = {fleshy = dmg},
					}, is_chase and muzzle_dir or dir)
				end
				break
			end
		end
	end

	-- Muzzle flash & tracer streak cleanly from muzzle_mg
	core.add_particlespawner({
		amount = 6,
		time = 0.05,
		minpos = vector.subtract(muzzle, 0.14),
		maxpos = vector.add(muzzle, 0.14),
		minvel = vector.multiply(muzzle_dir, 2),
		maxvel = vector.multiply(muzzle_dir, 6),
		minexptime = 0.08,
		maxexptime = 0.16,
		minsize = 2.4,
		maxsize = 4.2,
		texture = "stryker_explosion_particle.png",
		glow = 14,
	})

	local traj = vector.subtract(hit_pos, muzzle)
	local traj_len = vector.length(traj)
	local tdir = (traj_len > 0.05) and vector.divide(traj, traj_len) or muzzle_dir
	local fly_time = math.max(0.06, math.min(0.45, traj_len / 75))

	core.add_particle({
		pos = muzzle,
		velocity = vector.multiply(tdir, 75),
		expirationtime = fly_time,
		size = 2.6,
		texture = "stryker_spark_particle.png",
		glow = 14,
	})

	local streak_max = math.min(traj_len, 28)
	if streak_max > 2.0 then
		for _, frac in ipairs({0.14, 0.34, 0.58, 0.84}) do
			core.add_particle({
				pos = vector.add(muzzle, vector.multiply(tdir, streak_max * frac)),
				velocity = vector.multiply(tdir, 22),
				expirationtime = 0.11,
				size = 2.0,
				texture = "stryker_spark_particle.png",
				glow = 14,
			})
		end
	end

	core.add_particlespawner({
		amount = 8,
		time = 0.06,
		minpos = vector.subtract(hit_pos, 0.14),
		maxpos = vector.add(hit_pos, 0.14),
		minvel = {x = -2.5, y = 0.4, z = -2.5},
		maxvel = {x = 2.5, y = 3.5, z = 2.5},
		minexptime = 0.16,
		maxexptime = 0.35,
		minsize = 2.0,
		maxsize = 3.8,
		texture = "stryker_spark_particle.png",
		glow = 14,
	})

	veh.bullets = veh.bullets - 1
	veh.mg_cd = 0.10
	stryker.play_sound("stryker_mg", muzzle, 0.85, 48)
	return true
end
