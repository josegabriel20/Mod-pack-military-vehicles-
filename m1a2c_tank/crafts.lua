-- m1a2c_tank/crafts.lua
-- Craftable items, 4x4 Military Vehicle Bench recipe for M1A2C Tank, and ammo recipes

local S = core.get_translator("m1a2c_tank")

function m1a2c_tank.build_tank_description(hp, fuel, bullets, shells)
	return S("M1A2C Tank") .. "\n" ..
		S("Armored main battle tank. Right-click to enter, Sneak + Punch to pick up.") .. "\n" ..
		S("HP: @1/@2 | Fuel: @3% | Bullets: @4 | Shells: @5",
			math.floor(hp or m1a2c_tank.MAX_HP),
			m1a2c_tank.MAX_HP,
			math.floor(((fuel or m1a2c_tank.MAX_FUEL) / m1a2c_tank.MAX_FUEL) * 100 + 0.5),
			bullets or m1a2c_tank.MAX_BULLETS,
			shells or m1a2c_tank.MAX_SHELLS)
end

-- M1A2C Tank Deployable Item
core.register_craftitem("m1a2c_tank:tank", {
	description = m1a2c_tank.build_tank_description(),
	inventory_image = "m1a2c_tank_item.png",
	stack_max = 1,

	on_place = function(itemstack, placer, pointed_thing)
		if pointed_thing.type ~= "node" then
			return itemstack
		end
		local pos = vector.add(pointed_thing.above, {x = 0, y = -0.45, z = 0})
		local pname = placer and placer:get_player_name() or ""
		if pname ~= "" and core.is_protected(pos, pname) then
			core.chat_send_player(pname, S("Area is protected."))
			return itemstack
		end

		local meta = itemstack:get_meta()
		local state = {
			hp = tonumber(meta:get_string("hp")) or m1a2c_tank.MAX_HP,
			fuel = tonumber(meta:get_string("fuel")) or m1a2c_tank.MAX_FUEL,
			bullets = tonumber(meta:get_string("bullets")) or m1a2c_tank.MAX_BULLETS,
			shells = tonumber(meta:get_string("shells")) or m1a2c_tank.MAX_SHELLS,
		}

		local obj = core.add_entity(pos, "m1a2c_tank:tank", core.serialize(state))
		if obj and placer then
			obj:set_yaw(placer:get_look_horizontal())
			itemstack:take_item()
		end
		return itemstack
	end,
})

-- Machine Gun Ammo Box (100 Bullets)
core.register_craftitem("m1a2c_tank:ammo_box", {
	description = S("Machine Gun Ammo Box (100 Bullets)") .. "\n" ..
		S("7.62mm & .50 cal linked ammunition for M1A2C Tank machine guns."),
	inventory_image = "m1a2c_ammo_box.png",
	stack_max = 32,
})

-- 120mm Explosive Tank Shell
core.register_craftitem("m1a2c_tank:tank_shell", {
	description = S("120mm Explosive Tank Shell") .. "\n" ..
		S("High-explosive armor-piercing round for the M1A2C Tank cannon."),
	inventory_image = "m1a2c_shell_item.png",
	stack_max = 32,
})

-- Adaptive Recipes across Minetest Game, Supavoxel, Mineclonia, and MineClone 2
core.register_on_mods_loaded(function()
	local game = m1a2c_tank.detect_game()

	local metal_ingot
	local metal_block
	local gunpowder_or_tnt
	local copper_or_gold
	local optic_glass
	local core_engine

	if game == "minetest_game" then
		-- Keep Minetest Game recipe completely unchanged
		metal_ingot = m1a2c_tank.resolve_item({
			"default:steel_ingot",
			"group:metal",
		})
		metal_block = m1a2c_tank.resolve_item({
			"default:steelblock",
		}) or metal_ingot

		gunpowder_or_tnt = m1a2c_tank.resolve_item({
			"tnt:gunpowder",
			"tnt:tnt",
			"default:coal_lump",
			"group:coal",
		})

		copper_or_gold = m1a2c_tank.resolve_item({
			"default:copper_ingot",
			"default:gold_ingot",
		}) or metal_ingot

		optic_glass = m1a2c_tank.resolve_item({
			"default:glass",
			"group:glass",
		}) or metal_ingot

		core_engine = m1a2c_tank.resolve_item({
			"default:mese_block",
			"default:mese_crystal",
			"default:diamond",
		}) or metal_block
	elseif game == "mineclonia" or game == "mineclone2" then
		metal_ingot = m1a2c_tank.resolve_item({
			"mcl_core:iron_ingot",
			"default:steel_ingot",
			"group:metal",
		})
		metal_block = m1a2c_tank.resolve_item({
			"mcl_core:ironblock",
			"mcl_core:iron_block",
			"default:steelblock",
		}) or metal_ingot

		gunpowder_or_tnt = m1a2c_tank.resolve_item({
			"mcl_mobitems:gunpowder",
			"mcl_tnt:tnt",
			"mcl_core:coal_lump",
			"group:coal",
		})

		copper_or_gold = m1a2c_tank.resolve_item({
			"mcl_copper:copper_ingot",
			"mcl_core:gold_ingot",
			"default:copper_ingot",
			"default:gold_ingot",
		}) or metal_ingot

		optic_glass = m1a2c_tank.resolve_item({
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
		local engine_alts = m1a2c_tank.resolve_all_items(engine_candidates)
		if #engine_alts > 1 then
			core_engine = engine_alts
		elseif #engine_alts == 1 then
			core_engine = engine_alts[1]
		else
			core_engine = metal_block
		end
	else
		-- Supavoxel & generic Luanti games
		metal_ingot = m1a2c_tank.resolve_item({
			"supavoxel:iron_ingot",
			"supavoxel:steel_ingot",
			"sv_core:iron_ingot",
			"sv_core:steel_ingot",
			"sv_ores:iron_ingot",
			"mcl_core:iron_ingot",
			"default:steel_ingot",
		}) or m1a2c_tank.find_item_by_patterns(
			{"iron_ingot", "steel_ingot", "ingot_iron", "ingot_steel"},
			{"block", "nugget", "door", "fence", "stair", "slab", "bucket", "armor", "sword", "pick", "axe", "shovel"}
		) or m1a2c_tank.resolve_item({"group:metal"})

		metal_block = m1a2c_tank.resolve_item({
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
		}) or m1a2c_tank.find_item_by_patterns(
			{"ironblock", "iron_block", "steelblock", "steel_block"},
			{"stair", "slab", "wall", "fence", "door", "trapdoor", "bar"}
		) or metal_ingot

		gunpowder_or_tnt = m1a2c_tank.resolve_item({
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
		}) or m1a2c_tank.find_item_by_patterns(
			{"gunpowder", ":tnt", "coal_lump", ":coal"},
			{"block", "ore", "stone", "deepslate", "torch"}
		) or m1a2c_tank.resolve_item({"group:coal"})

		copper_or_gold = m1a2c_tank.resolve_item({
			"mcl_copper:copper_ingot",
			"mcl_core:gold_ingot",
			"supavoxel:copper_ingot",
			"supavoxel:gold_ingot",
			"sv_core:copper_ingot",
			"sv_core:gold_ingot",
			"default:copper_ingot",
			"default:gold_ingot",
		}) or m1a2c_tank.find_item_by_patterns(
			{"copper_ingot", "gold_ingot"},
			{"block", "nugget", "raw", "ore"}
		) or metal_ingot

		optic_glass = m1a2c_tank.resolve_item({
			"mcl_core:glass",
			"supavoxel:glass",
			"sv_core:glass",
			"sv_blocks:glass",
			"default:glass",
		}) or m1a2c_tank.find_item_by_patterns(
			{":glass"},
			{"pane", "bottle", "stained", "tinted", "door", "slab", "stair"}
		) or m1a2c_tank.resolve_item({"group:glass"}) or metal_ingot

		local sv_engine_alts = m1a2c_tank.resolve_all_items({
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
			local found_engine = m1a2c_tank.find_item_by_patterns(
				{"redstone_block", "redstoneblock", "mese_block", ":redstone", ":diamond"},
				{"ore", "torch", "lamp", "repeater", "comparator", "sword", "pick", "axe", "shovel", "armor"}
			)
			core_engine = found_engine or metal_block
		end
	end

	-- Craft Machine Gun Ammo Box (standard 3x3)
	if metal_ingot and gunpowder_or_tnt then
		core.register_craft({
			output = "m1a2c_tank:ammo_box 2",
			recipe = {
				{copper_or_gold, gunpowder_or_tnt, copper_or_gold},
				{metal_ingot, gunpowder_or_tnt, metal_ingot},
				{metal_ingot, metal_ingot, metal_ingot},
			},
		})
	elseif metal_ingot then
		core.register_craft({
			output = "m1a2c_tank:ammo_box 2",
			recipe = {
				{copper_or_gold, metal_ingot, copper_or_gold},
				{metal_ingot, copper_or_gold, metal_ingot},
				{metal_ingot, metal_ingot, metal_ingot},
			},
		})
	end

	-- Craft 120mm Explosive Tank Shells (standard 3x3)
	if metal_ingot and gunpowder_or_tnt then
		core.register_craft({
			output = "m1a2c_tank:tank_shell 4",
			recipe = {
				{"", copper_or_gold, ""},
				{metal_ingot, gunpowder_or_tnt, metal_ingot},
				{metal_ingot, gunpowder_or_tnt, metal_ingot},
			},
		})
	elseif metal_ingot then
		core.register_craft({
			output = "m1a2c_tank:tank_shell 4",
			recipe = {
				{"", copper_or_gold, ""},
				{metal_ingot, copper_or_gold, metal_ingot},
				{metal_ingot, metal_ingot, metal_ingot},
			},
		})
	end

	-- Register M1A2C Tank 4x4 Recipe EXCLUSIVELY on the Military Vehicle Workbench!
	if military_vehicle_bench and military_vehicle_bench.register_recipe and metal_ingot and metal_block then
		military_vehicle_bench.register_recipe({
			output = "m1a2c_tank:tank",
			label = S("M1A2C Tank (4x4 Assembly)"),
			recipe = {
				{metal_ingot, optic_glass, metal_ingot, metal_ingot},
				{metal_block, core_engine, metal_block, "m1a2c_tank:tank_shell"},
				{metal_block, "military_fuel:jerrycan", "m1a2c_tank:ammo_box", metal_block},
				{metal_block, metal_block, metal_block, metal_block},
			},
		})

		-- Also register ordnance recipes on the 4x4 bench as convenience
		if gunpowder_or_tnt then
			military_vehicle_bench.register_recipe({
				output = "m1a2c_tank:tank_shell 8",
				recipe = {
					{"", copper_or_gold, copper_or_gold, ""},
					{"", metal_ingot, metal_ingot, ""},
					{"", gunpowder_or_tnt, gunpowder_or_tnt, ""},
					{"", metal_ingot, metal_ingot, ""},
				},
			})
			military_vehicle_bench.register_recipe({
				output = "m1a2c_tank:ammo_box 4",
				recipe = {
					{copper_or_gold, copper_or_gold, copper_or_gold, copper_or_gold},
					{metal_ingot, gunpowder_or_tnt, gunpowder_or_tnt, metal_ingot},
					{metal_ingot, gunpowder_or_tnt, gunpowder_or_tnt, metal_ingot},
					{metal_ingot, metal_ingot, metal_ingot, metal_ingot},
				},
			})
		end
	end
end)
