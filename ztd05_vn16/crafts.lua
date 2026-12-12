-- ztd05_vn16/crafts.lua
-- Craftable items, 4x4 Military Vehicle Bench recipe for ZTD-05 / VN16, and ammo recipes

local S = core.get_translator("ztd05_vn16")

local function is_water_node_simple(nodename)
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

function ztd05_vn16.build_vehicle_description(hp, fuel, bullets, shells)
	return S("ZTD-05 / VN16 Amphibious Tank") .. "\n" ..
		S("Amphibious assault vehicle. Floats & drives at full speed on water. Right-click to enter, Sneak + Punch to pick up.") .. "\n" ..
		S("HP: @1/@2 | Fuel: @3% | Bullets: @4 | Shells: @5",
			math.floor(hp or ztd05_vn16.MAX_HP),
			ztd05_vn16.MAX_HP,
			math.floor(((fuel or ztd05_vn16.MAX_FUEL) / ztd05_vn16.MAX_FUEL) * 100 + 0.5),
			bullets or ztd05_vn16.MAX_BULLETS,
			shells or ztd05_vn16.MAX_SHELLS)
end

-- ZTD-05 / VN16 Deployable Item (placeable on BOTH land and water)
core.register_craftitem("ztd05_vn16:vehicle", {
	description = ztd05_vn16.build_vehicle_description(),
	inventory_image = "ztd05_vehicle_item.png",
	liquids_pointable = true,
	stack_max = 1,

	on_place = function(itemstack, placer, pointed_thing)
		if pointed_thing.type ~= "node" then
			return itemstack
		end
		local under_node = core.get_node_or_nil(pointed_thing.under)
		local pos
		if under_node and is_water_node_simple(under_node.name) then
			pos = {x = pointed_thing.under.x, y = pointed_thing.under.y - 0.60, z = pointed_thing.under.z}
		else
			pos = vector.add(pointed_thing.above, {x = 0, y = -0.45, z = 0})
		end

		local pname = placer and placer:get_player_name() or ""
		if pname ~= "" and core.is_protected(pos, pname) then
			core.chat_send_player(pname, S("Area is protected."))
			return itemstack
		end

		local meta = itemstack:get_meta()
		local state = {
			hp = tonumber(meta:get_string("hp")) or ztd05_vn16.MAX_HP,
			fuel = tonumber(meta:get_string("fuel")) or ztd05_vn16.MAX_FUEL,
			bullets = tonumber(meta:get_string("bullets")) or ztd05_vn16.MAX_BULLETS,
			shells = tonumber(meta:get_string("shells")) or ztd05_vn16.MAX_SHELLS,
		}

		local obj = core.add_entity(pos, "ztd05_vn16:vehicle", core.serialize(state))
		if obj and placer then
			obj:set_yaw(placer:get_look_horizontal())
			itemstack:take_item()
		end
		return itemstack
	end,
})

-- Machine Gun Ammo Box (100 Bullets)
core.register_craftitem("ztd05_vn16:ammo_box", {
	description = S("ZTD-05 Machine Gun Ammo Box (100 Bullets)") .. "\n" ..
		S("7.62mm linked ammunition fired through the ZTD-05 / VN16 main cannon."),
	inventory_image = "ztd05_ammo_box.png",
	stack_max = 32,
})

-- 105mm Explosive Assault Shell
core.register_craftitem("ztd05_vn16:shell", {
	description = S("105mm Explosive Assault Shell") .. "\n" ..
		S("High-explosive round for the ZTD-05 / VN16 amphibious cannon."),
	inventory_image = "ztd05_shell_item.png",
	stack_max = 32,
})

-- Adaptive Recipes across Minetest Game, Supavoxel, VoxelLibre / MineClone2, and Mineclonia
core.register_on_mods_loaded(function()
	local game = ztd05_vn16.detect_game()

	local metal_ingot
	local metal_block
	local gunpowder_or_tnt
	local copper_or_gold
	local optic_glass
	local core_engine
	local buoyancy_wood

	if game == "minetest_game" then
		metal_ingot = ztd05_vn16.resolve_item({
			"default:steel_ingot",
			"group:metal",
		})
		metal_block = ztd05_vn16.resolve_item({
			"default:steelblock",
		}) or metal_ingot

		gunpowder_or_tnt = ztd05_vn16.resolve_item({
			"tnt:gunpowder",
			"tnt:tnt",
			"default:coal_lump",
			"group:coal",
		})

		copper_or_gold = ztd05_vn16.resolve_item({
			"default:copper_ingot",
			"default:gold_ingot",
		}) or metal_ingot

		optic_glass = ztd05_vn16.resolve_item({
			"default:glass",
			"group:glass",
		}) or metal_ingot

		core_engine = ztd05_vn16.resolve_item({
			"default:mese_block",
			"default:mese_crystal",
			"default:diamond",
		}) or metal_block

		buoyancy_wood = ztd05_vn16.resolve_item({
			"group:wood",
			"default:wood",
		}) or copper_or_gold
	elseif game == "mineclonia" or game == "mineclone2" then
		metal_ingot = ztd05_vn16.resolve_item({
			"mcl_core:iron_ingot",
			"default:steel_ingot",
			"group:metal",
		})
		metal_block = ztd05_vn16.resolve_item({
			"mcl_core:ironblock",
			"mcl_core:iron_block",
			"default:steelblock",
		}) or metal_ingot

		gunpowder_or_tnt = ztd05_vn16.resolve_item({
			"mcl_mobitems:gunpowder",
			"mcl_tnt:tnt",
			"mcl_core:coal_lump",
			"group:coal",
		})

		copper_or_gold = ztd05_vn16.resolve_item({
			"mcl_copper:copper_ingot",
			"mcl_core:gold_ingot",
			"default:copper_ingot",
			"default:gold_ingot",
		}) or metal_ingot

		optic_glass = ztd05_vn16.resolve_item({
			"mcl_core:glass",
			"default:glass",
			"group:glass",
		}) or metal_ingot

		local engine_candidates = (game == "mineclonia") and {
			"mcl_redstone:redstone_block",
			"mcl_redstone:redstone",
			"mesecons_torch:redstoneblock",
			"mesecons:redstone",
			"mcl_core:diamondblock",
			"mcl_core:diamond",
		} or {
			"mesecons_torch:redstoneblock",
			"mesecons:redstone",
			"mcl_redstone:redstone_block",
			"mcl_redstone:redstone",
			"mcl_core:diamondblock",
			"mcl_core:diamond",
		}
		local engine_alts = ztd05_vn16.resolve_all_items(engine_candidates)
		if #engine_alts > 1 then
			core_engine = engine_alts
		elseif #engine_alts == 1 then
			core_engine = engine_alts[1]
		else
			core_engine = metal_block
		end

		buoyancy_wood = ztd05_vn16.resolve_item({
			"group:wood",
			"mcl_core:wood",
		}) or copper_or_gold
	else
		-- Supavoxel & generic Luanti games
		metal_ingot = ztd05_vn16.resolve_item({
			"supavoxel:iron_ingot",
			"supavoxel:steel_ingot",
			"sv_core:iron_ingot",
			"sv_core:steel_ingot",
			"sv_ores:iron_ingot",
			"mcl_core:iron_ingot",
			"default:steel_ingot",
		}) or ztd05_vn16.find_item_by_patterns(
			{"iron_ingot", "steel_ingot", "ingot_iron", "ingot_steel"},
			{"block", "nugget", "door", "fence", "stair", "slab", "bucket", "armor", "sword", "pick", "axe", "shovel"}
		) or ztd05_vn16.resolve_item({"group:metal"})

		metal_block = ztd05_vn16.resolve_item({
			"supavoxel:iron_block",
			"supavoxel:ironblock",
			"supavoxel:steel_block",
			"supavoxel:steelblock",
			"sv_core:iron_block",
			"sv_core:ironblock",
			"sv_blocks:iron_block",
			"mcl_core:ironblock",
			"mcl_core:iron_block",
			"default:steelblock",
		}) or ztd05_vn16.find_item_by_patterns(
			{"ironblock", "iron_block", "steelblock", "steel_block"},
			{"stair", "slab", "wall", "fence", "door", "trapdoor", "bar"}
		) or metal_ingot

		gunpowder_or_tnt = ztd05_vn16.resolve_item({
			"mcl_mobitems:gunpowder",
			"supavoxel:gunpowder",
			"sv_core:gunpowder",
			"tnt:gunpowder",
			"mcl_tnt:tnt",
			"sv_tnt:tnt",
			"tnt:tnt",
			"mcl_core:coal_lump",
			"supavoxel:coal",
			"sv_core:coal",
			"default:coal_lump",
		}) or ztd05_vn16.find_item_by_patterns(
			{"gunpowder", ":tnt", "coal_lump", ":coal"},
			{"block", "ore", "stone", "deepslate", "torch"}
		) or ztd05_vn16.resolve_item({"group:coal"})

		copper_or_gold = ztd05_vn16.resolve_item({
			"mcl_copper:copper_ingot",
			"mcl_core:gold_ingot",
			"supavoxel:copper_ingot",
			"supavoxel:gold_ingot",
			"sv_core:copper_ingot",
			"sv_core:gold_ingot",
			"default:copper_ingot",
			"default:gold_ingot",
		}) or ztd05_vn16.find_item_by_patterns(
			{"copper_ingot", "gold_ingot"},
			{"block", "nugget", "raw", "ore"}
		) or metal_ingot

		optic_glass = ztd05_vn16.resolve_item({
			"mcl_core:glass",
			"supavoxel:glass",
			"sv_core:glass",
			"sv_blocks:glass",
			"default:glass",
		}) or ztd05_vn16.find_item_by_patterns(
			{":glass"},
			{"pane", "bottle", "stained", "tinted", "door", "slab", "stair"}
		) or ztd05_vn16.resolve_item({"group:glass"}) or metal_ingot

		local sv_engine_alts = ztd05_vn16.resolve_all_items({
			"mcl_redstone:redstone_block",
			"mesecons_torch:redstoneblock",
			"supavoxel:redstone_block",
			"sv_core:redstone_block",
			"default:mese_block",
			"supavoxel:mese_block",
			"mcl_redstone:redstone",
			"mesecons:redstone",
			"default:mese_crystal",
			"mcl_core:diamondblock",
			"mcl_core:diamond",
			"default:diamond",
		})
		if #sv_engine_alts > 1 then
			core_engine = sv_engine_alts
		elseif #sv_engine_alts == 1 then
			core_engine = sv_engine_alts[1]
		else
			local found_engine = ztd05_vn16.find_item_by_patterns(
				{"redstone_block", "redstoneblock", "mese_block", ":redstone", ":diamond"},
				{"ore", "torch", "lamp", "repeater", "comparator", "sword", "pick", "axe", "shovel", "armor"}
			)
			core_engine = found_engine or metal_block
		end

		buoyancy_wood = ztd05_vn16.resolve_item({
			"group:wood",
			"supavoxel:wood",
			"sv_core:wood",
			"mcl_core:wood",
			"default:wood",
		}) or copper_or_gold
	end

	-- Register ZTD-05 / VN16 4x4 Recipes EXCLUSIVELY on the 4x4 Military Vehicle Workbench (no 3x3 bench recipes)
	if military_vehicle_bench and military_vehicle_bench.register_recipe and metal_ingot and metal_block then
		military_vehicle_bench.register_recipe({
			output = "ztd05_vn16:vehicle",
			label = S("ZTD-05 / VN16 Amphibious Tank (4x4)"),
			recipe = {
				{optic_glass, metal_ingot, metal_ingot, "ztd05_vn16:shell"},
				{metal_block, core_engine, metal_block, "ztd05_vn16:ammo_box"},
				{metal_block, "military_fuel:jerrycan", buoyancy_wood, metal_block},
				{copper_or_gold, metal_block, metal_block, copper_or_gold},
			},
		})

		if gunpowder_or_tnt then
			military_vehicle_bench.register_recipe({
				output = "ztd05_vn16:shell 8",
				recipe = {
					{"", metal_ingot, metal_ingot, ""},
					{"", copper_or_gold, copper_or_gold, ""},
					{"", gunpowder_or_tnt, gunpowder_or_tnt, ""},
					{"", copper_or_gold, copper_or_gold, ""},
				},
			})
			military_vehicle_bench.register_recipe({
				output = "ztd05_vn16:ammo_box 4",
				recipe = {
					{metal_ingot, copper_or_gold, copper_or_gold, metal_ingot},
					{copper_or_gold, gunpowder_or_tnt, gunpowder_or_tnt, copper_or_gold},
					{metal_ingot, gunpowder_or_tnt, gunpowder_or_tnt, metal_ingot},
					{metal_ingot, metal_ingot, metal_ingot, metal_ingot},
				},
			})
		else
			military_vehicle_bench.register_recipe({
				output = "ztd05_vn16:shell 8",
				recipe = {
					{"", metal_ingot, metal_ingot, ""},
					{"", copper_or_gold, copper_or_gold, ""},
					{"", metal_ingot, metal_ingot, ""},
					{"", copper_or_gold, copper_or_gold, ""},
				},
			})
			military_vehicle_bench.register_recipe({
				output = "ztd05_vn16:ammo_box 4",
				recipe = {
					{metal_ingot, copper_or_gold, copper_or_gold, metal_ingot},
					{copper_or_gold, metal_ingot, metal_ingot, copper_or_gold},
					{metal_ingot, copper_or_gold, copper_or_gold, metal_ingot},
					{metal_ingot, metal_ingot, metal_ingot, metal_ingot},
				},
			})
		end
	end
end)
