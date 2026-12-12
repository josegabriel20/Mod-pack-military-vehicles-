-- m1a2c_tank/compat.lua
-- Multi-game compatibility & TNT-grade explosion engine
-- Supports Minetest Game, Supavoxel, and Mineclonia

m1a2c_tank = m1a2c_tank or {}

function m1a2c_tank.resolve_item(candidates)
	for _, itemname in ipairs(candidates) do
		if itemname:sub(1, 6) == "group:" or core.registered_items[itemname] then
			return itemname
		end
	end
	return nil
end

function m1a2c_tank.detect_game()
	if core.get_game_info then
		local info = core.get_game_info()
		local gid = info and ((info.id or "") .. " " .. (info.title or "")):lower() or ""
		if gid:find("supavoxel", 1, true) or gid:find("supavolxel", 1, true) then
			return "supavoxel"
		elseif gid:find("mineclone2", 1, true) or gid:find("voxelibre", 1, true) then
			return "mineclone2"
		elseif gid:find("mineclonia", 1, true) then
			return "mineclonia"
		end
	end
	if core.get_modpath("supavoxel") or core.get_modpath("sv_core")
			or core.get_modpath("sv_player") or core.get_modpath("sv_tnt") then
		return "supavoxel"
	elseif core.get_modpath("mcl_explosions") or core.get_modpath("mcl_core")
			or core.get_modpath("mcl_player") or core.get_modpath("mcl_wieldview") then
		return "mineclonia"
	elseif core.get_modpath("tnt") or core.get_modpath("default") then
		return "minetest_game"
	end
	return "generic"
end

function m1a2c_tank.is_mcl_or_supavoxel()
	local game = m1a2c_tank.detect_game()
	return game == "mineclonia" or game == "mineclone2" or game == "supavoxel"
end

function m1a2c_tank.play_sound(spec, pos, gain, max_hear_distance)
	core.sound_play(spec, {
		pos = pos,
		gain = gain or 1.0,
		max_hear_distance = max_hear_distance or 48,
	}, true)
end

-- Check if a player is currently inside a tank hull (armored immunity)
function m1a2c_tank.is_player_protected(player)
	if not player or not player:is_player() then
		return false
	end
	local pname = player:get_player_name()
	local state = m1a2c_tank.active_drivers and m1a2c_tank.active_drivers[pname]
	return state and state.seat_mode == "inside"
end

-- Universal TNT-grade voxel crater engine (fallback / Supavoxel / custom games)
local function destroy_nodes_tnt_style(center, radius, attacker_name)
	local r_ceil = math.ceil(radius)
	local drops = {}
	for dx = -r_ceil, r_ceil do
		for dy = -r_ceil, r_ceil do
			for dz = -r_ceil, r_ceil do
				local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
				if dist <= radius then
					local p = {x = math.floor(center.x + 0.5) + dx,
					           y = math.floor(center.y + 0.5) + dy,
					           z = math.floor(center.z + 0.5) + dz}
					local node = core.get_node_or_nil(p)
					if node and node.name ~= "air" and node.name ~= "ignore" then
						local def = core.registered_nodes[node.name]
						if def then
							local unbreakable = (def.groups and (def.groups.unbreakable or 0) > 0)
								or (def.groups and (def.groups.immortal or 0) > 0)
								or def.diggable == false
							local protected = attacker_name and attacker_name ~= ""
								and core.is_protected(p, attacker_name)
							if not unbreakable and not protected then
								local blast_res = def._mcl_blast_resistance or 1
								-- Strong TNT strength (~4.5): destroys stone/wood/dirt, spares obsidian-tier (>100)
								if blast_res <= 100 and (dist <= radius * 0.72 or math.random() < 0.75) then
									local ndrops = core.get_node_drops(node.name, "")
									core.remove_node(p)
									if ndrops and math.random() < 0.35 then
										for _, d in ipairs(ndrops) do
											table.insert(drops, {pos = p, item = d})
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end
	for _, d in ipairs(drops) do
		core.add_item(d.pos, d.item)
	end
end

-- Strong TNT-grade explosion adapted to Minetest Game, Supavoxel, and Mineclonia
function m1a2c_tank.explode(pos, attacker_obj, source_tank)
	local radius = 4.2
	local damage_radius = 6.5
	local max_damage = 30
	local attacker_name = ""
	if attacker_obj and attacker_obj:is_player() then
		attacker_name = attacker_obj:get_player_name()
	end

	m1a2c_tank.play_sound("m1a2c_explosion", pos, 1.4, 72)

	-- Explosion & smoke visual burst
	core.add_particlespawner({
		amount = 36,
		time = 0.15,
		minpos = vector.subtract(pos, 0.8),
		maxpos = vector.add(pos, 0.8),
		minvel = {x = -6, y = 1, z = -6},
		maxvel = {x = 6, y = 8, z = 6},
		minacc = {x = 0, y = -2, z = 0},
		maxacc = {x = 0, y = 1, z = 0},
		minexptime = 0.4,
		maxexptime = 1.0,
		minsize = 4,
		maxsize = 9,
		texture = "m1a2c_explosion_particle.png",
		glow = 12,
	})

	core.add_particlespawner({
		amount = 28,
		time = 0.25,
		minpos = vector.subtract(pos, 1.2),
		maxpos = vector.add(pos, 1.2),
		minvel = {x = -3, y = 2, z = -3},
		maxvel = {x = 3, y = 6, z = 3},
		minexptime = 1.0,
		maxexptime = 2.0,
		minsize = 5,
		maxsize = 11,
		texture = "m1a2c_smoke_particle.png",
	})

	-- Game-specific strong TNT terrain destruction
	local game = m1a2c_tank.detect_game()
	local used_native_tnt = false

	if (game == "mineclonia" or game == "mineclone2") and mcl_explosions and mcl_explosions.explode then
		local ok = pcall(mcl_explosions.explode, pos, 4.5, {
			drop_chance = 0.35,
			griefing = true,
			fire = false,
			max_blast_resistance = 1200,
		}, attacker_obj)
		if not ok then
			ok = pcall(mcl_explosions.explode, pos, 4.5, attacker_obj)
		end
		used_native_tnt = ok
	elseif tnt and tnt.boom then
		local ok = pcall(tnt.boom, pos, {
			radius = 4,
			damage_radius = 0, -- area damage handled uniformly below
			explode_center = true,
			disable_drops = false,
		})
		used_native_tnt = ok
	elseif sv_tnt and sv_tnt.boom then
		local ok = pcall(sv_tnt.boom, pos, {radius = 4, damage_radius = 0})
		used_native_tnt = ok
	end

	if not used_native_tnt then
		destroy_nodes_tnt_style(pos, radius, attacker_name)
	end

	-- Uniform Area Damage across Minetest Game, Supavoxel, and Mineclonia
	local objects = core.get_objects_inside_radius(pos, damage_radius)
	for _, obj in ipairs(objects) do
		if obj ~= source_tank then
			local opos = obj:get_pos()
			if opos then
				local dist = vector.distance(pos, opos)
				local factor = math.max(0.15, 1.0 - (dist / damage_radius))
				local dmg = math.floor(max_damage * factor)
				if dmg > 0 then
					if obj:is_player() then
						if not m1a2c_tank.is_player_protected(obj) then
							obj:punch(attacker_obj or obj, 1.0, {
								full_punch_interval = 1.0,
								damage_groups = {fleshy = dmg},
							}, vector.direction(pos, opos))
						end
					else
						local ent = obj:get_luaentity()
						-- Reduce blast damage slightly on tanks themselves so armor stays tough
						local final_dmg = (ent and ent.name == "m1a2c_tank:tank") and math.max(5, math.floor(dmg * 0.5)) or dmg
						obj:punch(attacker_obj or obj, 1.0, {
							full_punch_interval = 1.0,
							damage_groups = {fleshy = final_dmg},
						}, vector.direction(pos, opos))
					end
				end
			end
		end
	end
end
