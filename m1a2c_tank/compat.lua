-- m1a2c_tank/compat.lua
-- Multi-game compatibility & TNT-grade explosion engine
-- Supports Minetest Game, Supavoxel, and Mineclonia

m1a2c_tank = m1a2c_tank or {}

function m1a2c_tank.resolve_alias(itemname)
	if type(itemname) ~= "string" or itemname == "" then
		return ""
	end
	local seen = {}
	local cur = itemname
	while core.registered_aliases and core.registered_aliases[cur] and not seen[cur] do
		seen[cur] = true
		cur = core.registered_aliases[cur]
	end
	return cur
end

local function group_has_items(grp)
	for _, def in pairs(core.registered_items) do
		if def and def.groups and (def.groups[grp] or 0) > 0 then
			return true
		end
	end
	return false
end

function m1a2c_tank.resolve_item(candidates)
	for _, itemname in ipairs(candidates) do
		if itemname:sub(1, 6) == "group:" then
			if group_has_items(itemname:sub(7)) then
				return itemname
			end
		else
			local resolved = m1a2c_tank.resolve_alias(itemname)
			if resolved ~= "" and core.registered_items[resolved] then
				return resolved
			end
		end
	end
	return nil
end

function m1a2c_tank.resolve_all_items(candidates)
	local out = {}
	local seen = {}
	for _, itemname in ipairs(candidates) do
		local match = nil
		if itemname:sub(1, 6) == "group:" then
			if group_has_items(itemname:sub(7)) then
				match = itemname
			end
		else
			local resolved = m1a2c_tank.resolve_alias(itemname)
			if resolved ~= "" and core.registered_items[resolved] then
				match = resolved
			end
		end
		if match and not seen[match] then
			seen[match] = true
			table.insert(out, match)
		end
	end
	return out
end

function m1a2c_tank.find_item_by_patterns(patterns, exclude_patterns)
	local matches = {}
	for name, def in pairs(core.registered_items) do
		if name ~= "" and def and ((def.groups and (def.groups.not_in_creative_inventory or 0) == 0) or not def.groups) then
			local lname = name:lower()
			local excluded = false
			if exclude_patterns then
				for _, ex in ipairs(exclude_patterns) do
					if lname:find(ex, 1, true) then
						excluded = true
						break
					end
				end
			end
			if not excluded then
				for prio, pat in ipairs(patterns) do
					if lname:find(pat, 1, true) then
						table.insert(matches, {name = name, prio = prio})
						break
					end
				end
			end
		end
	end
	if #matches > 0 then
		table.sort(matches, function(a, b)
			if a.prio ~= b.prio then
				return a.prio < b.prio
			end
			if #a.name ~= #b.name then
				return #a.name < #b.name
			end
			return a.name < b.name
		end)
		return matches[1].name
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
		elseif gid:find("minetest", 1, true) then
			return "minetest_game"
		end
	end
	if core.get_modpath("supavoxel") or core.get_modpath("sv_core")
			or core.get_modpath("sv_player") or core.get_modpath("sv_tnt")
			or core.get_modpath("sv_blocks") or core.get_modpath("sv_ores") then
		return "supavoxel"
	elseif core.get_modpath("mcl_redstone") then
		return "mineclonia"
	elseif core.get_modpath("mcl_explosions") or core.get_modpath("mcl_core")
			or core.get_modpath("mcl_player") or core.get_modpath("mcl_wieldview") then
		if core.get_modpath("mesecons") then
			return "mineclone2"
		end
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

function m1a2c_tank.is_mineclonia()
	local game = m1a2c_tank.detect_game()
	return game == "mineclonia" or game == "mineclone2"
end

function m1a2c_tank.play_sound(spec, pos, gain, max_hear_distance)
	core.sound_play(spec, {
		pos = pos,
		gain = gain or 1.0,
		max_hear_distance = max_hear_distance or 48,
	}, true)
end

-- Check if a player is currently inside a tank hull (armored immunity; exposed top turret gunner is NOT immune)
function m1a2c_tank.is_player_protected(player)
	if not player or not player:is_player() then
		return false
	end
	local pname = player:get_player_name()
	local tank = m1a2c_tank.active_drivers and m1a2c_tank.active_drivers[pname]
	return tank ~= nil and tank.driver_name == pname
end

local function is_node_indestructible(node_name, def, pos, attacker_name)
	if not node_name or node_name == "air" or node_name == "ignore" or not def then
		return true
	end
	if (def.groups and (def.groups.unbreakable or 0) > 0)
			or (def.groups and (def.groups.immortal or 0) > 0)
			or def.diggable == false then
		return true
	end
	if attacker_name and attacker_name ~= "" and core.is_protected(pos, attacker_name) then
		return true
	end
	return false
end

-- Heavy voxel crater engine that also clears custom/village blocks within blast range
local function destroy_nodes_heavy(center, radius, attacker_name, force_sweep)
	local r_ceil = math.ceil(radius)
	local drops = {}
	for dx = -r_ceil, r_ceil do
		for dy = -r_ceil, r_ceil do
			for dz = -r_ceil, r_ceil do
				local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
				if dist <= radius then
					local p = {
						x = math.floor(center.x + 0.5) + dx,
						y = math.floor(center.y + 0.5) + dy,
						z = math.floor(center.z + 0.5) + dz,
					}
					local node = core.get_node_or_nil(p)
					if node then
						local def = core.registered_nodes[node.name]
						if not is_node_indestructible(node.name, def, p, attacker_name) then
							local blast_res = def._mcl_blast_resistance or 1
							local destroy_chance = (dist <= radius * 0.85) and 1.0 or 0.92
							if blast_res <= 1200 and (force_sweep or math.random() < destroy_chance) then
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
	for _, d in ipairs(drops) do
		core.add_item(d.pos, d.item)
	end
end

-- Heavy explosive blast adapted to Minetest Game, Supavoxel, and Mineclonia
function m1a2c_tank.explode(pos, attacker_obj, source_tank)
	local radius = 5.6
	local damage_radius = 9.0
	local max_damage = 75
	local attacker_name = ""
	if attacker_obj and attacker_obj:is_player() then
		attacker_name = attacker_obj:get_player_name()
	end

	m1a2c_tank.play_sound("m1a2c_explosion", pos, 1.6, 84)

	-- Explosion & smoke visual burst
	core.add_particlespawner({
		amount = 48,
		time = 0.18,
		minpos = vector.subtract(pos, 1.0),
		maxpos = vector.add(pos, 1.0),
		minvel = {x = -7, y = 1.5, z = -7},
		maxvel = {x = 7, y = 9, z = 7},
		minacc = {x = 0, y = -2, z = 0},
		maxacc = {x = 0, y = 1, z = 0},
		minexptime = 0.4,
		maxexptime = 1.1,
		minsize = 4.5,
		maxsize = 10,
		texture = "m1a2c_explosion_particle.png",
		glow = 14,
	})

	core.add_particlespawner({
		amount = 36,
		time = 0.28,
		minpos = vector.subtract(pos, 1.4),
		maxpos = vector.add(pos, 1.4),
		minvel = {x = -3.5, y = 2, z = -3.5},
		maxvel = {x = 3.5, y = 6.5, z = 3.5},
		minexptime = 1.0,
		maxexptime = 2.1,
		minsize = 5.5,
		maxsize = 12,
		texture = "m1a2c_smoke_particle.png",
	})

	local game = m1a2c_tank.detect_game()
	local used_native_tnt = false

	if (game == "mineclonia" or game == "mineclone2") and mcl_explosions and mcl_explosions.explode then
		local ok = pcall(mcl_explosions.explode, pos, 6.0, {
			drop_chance = 0.35,
			griefing = true,
			fire = false,
			max_blast_resistance = 1200,
		}, attacker_obj)
		if not ok then
			ok = pcall(mcl_explosions.explode, pos, 6.0, attacker_obj)
		end
		used_native_tnt = ok
	elseif tnt and tnt.boom then
		local ok = pcall(tnt.boom, pos, {
			radius = 5,
			damage_radius = 0, -- area damage handled uniformly below
			explode_center = true,
			disable_drops = false,
		})
		used_native_tnt = ok
	elseif sv_tnt and sv_tnt.boom then
		local ok = pcall(sv_tnt.boom, pos, {radius = 5, damage_radius = 0})
		used_native_tnt = ok
	end

	-- Run heavy sweep if native TNT wasn't used, or as a backup pass so village blocks don't survive intact
	if not used_native_tnt then
		destroy_nodes_heavy(pos, radius, attacker_name, false)
	else
		destroy_nodes_heavy(pos, radius * 0.85, attacker_name, true)
	end

	-- Uniform Area Damage across Minetest Game, Supavoxel, and Mineclonia
	local objects = core.get_objects_inside_radius(pos, damage_radius)
	for _, obj in ipairs(objects) do
		if obj ~= source_tank then
			local opos = obj:get_pos()
			if opos then
				local dist = vector.distance(pos, opos)
				local factor = math.max(0.25, 1.0 - (dist / damage_radius))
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
						local final_dmg = (ent and ent.name == "m1a2c_tank:tank") and math.max(12, math.floor(dmg * 0.5)) or dmg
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
