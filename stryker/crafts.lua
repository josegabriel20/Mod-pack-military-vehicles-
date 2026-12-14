-- stryker/crafts.lua
-- Craftable items, 4x4 Military Vehicle Bench recipe for Stryker 8x8, and RWS ordnance recipes

local S = core.get_translator("stryker")

function stryker.build_vehicle_description(hp, fuel, bullets, grenades)
	return S("Stryker 8x8 IFV") .. "\n" ..
		S("8x8 Armored Infantry Fighting Vehicle. Right-click to enter, Sneak + Punch to pick up.") .. "\n" ..
		S("HP: @1/@2 | Fuel: @3% | .50 Cal: @4 | 40mm: @5",
			math.floor(hp or stryker.MAX_HP),
			stryker.MAX_HP,
			math.floor(((fuel or stryker.MAX_FUEL) / stryker.MAX_FUEL) * 100 + 0.5),
			bullets or stryker.MAX_BULLETS,
			grenades or stryker.MAX_GRENADES)
end

-- Stryker 8x8 Deployable Item
core.register_craftitem("stryker:vehicle", {
	description = stryker.build_vehicle_description(),
	inventory_image = "stryker_item.png",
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
			hp = tonumber(meta:get_string("hp")) or stryker.MAX_HP,
			fuel = tonumber(meta:get_string("fuel")) or stryker.MAX_FUEL,
			bullets = tonumber(meta:get_string("bullets")) or stryker.MAX_BULLETS,
			grenades = tonumber(meta:get_string("grenades")) or stryker.MAX_GRENADES,
		}

		local obj = core.add_entity(pos, "stryker:vehicle", core.serialize(state))
		if obj and placer then
			obj:set_yaw(placer:get_look_horizontal())
			itemstack:take_item()
		end
		return itemstack
	end,
})

-- .50 Cal Heavy Machine Gun Ammo Box (100 Bullets)
core.register_craftitem("stryker:ammo_box", {
	description = S("Stryker .50 Cal Ammo Box (100 Bullets)") .. "\n" ..
		S("12.7mm linked ammunition for the Stryker RWS heavy machine gun."),
	inventory_image = "stryker_ammo_box.png",
	stack_max = 32,
})

-- 40mm HEDP Grenade Box (8 Grenades)
core.register_craftitem("stryker:grenade_box", {
	description = S("40mm HEDP Grenade Box (8 Grenades)") .. "\n" ..
		S("Explosive 40mm belts for the Stryker Mk19 automatic grenade launcher."),
	inventory_image = "stryker_grenade_box.png",
	stack_max = 32,
})

core.register_on_mods_loaded(function()
	local game = stryker.detect_game()

	local metal_ingot
	local metal_block
	local gunpowder_or_tnt
	local copper_or_gold
	local optic_glass
	local core_engine
	local tire_coal

	if game == "minetest_game" then
		metal_ingot = stryker.resolve_item({"default:steel_ingot", "group:metal"})
		metal_block = stryker.resolve_item({"default:steelblock"}) or metal_ingot
		gunpowder_or_tnt = stryker.resolve_item({"tnt:gunpowder", "tnt:tnt", "default:coal_lump", "group:coal"})
		copper_or_gold = stryker.resolve_item({"default:copper_ingot", "default:gold_ingot"}) or metal_ingot
		optic_glass = stryker.resolve_item({"default:glass", "group:glass"}) or metal_ingot
		core_engine = stryker.resolve_item({"default:mese_block", "default:mese_crystal", "default:diamond"}) or metal_block
		tire_coal = stryker.resolve_item({"default:coalblock", "default:coal_lump", "group:coal"}) or metal_ingot
	elseif game == "mineclonia" or game == "mineclone2" then
		metal_ingot = stryker.resolve_item({"mcl_core:iron_ingot", "default:steel_ingot", "group:metal"})
		metal_block = stryker.resolve_item({"mcl_core:ironblock", "mcl_core:iron_block", "default:steelblock"}) or metal_ingot
		gunpowder_or_tnt = stryker.resolve_item({"mcl_mobitems:gunpowder", "mcl_tnt:tnt", "mcl_core:coal_lump", "group:coal"})
		copper_or_gold = stryker.resolve_item({"mcl_copper:copper_ingot", "mcl_core:gold_ingot", "default:copper_ingot", "default:gold_ingot"}) or metal_ingot
		optic_glass = stryker.resolve_item({"mcl_core:glass", "default:glass", "group:glass"}) or metal_ingot
		tire_coal = stryker.resolve_item({"mcl_core:coalblock", "mcl_core:coal_lump", "group:coal"}) or metal_ingot

		local engine_alts = stryker.resolve_all_items({
			"mcl_redstone:redstone_block",
			"mesecons_torch:redstoneblock",
			"mcl_redstone:redstone",
			"mesecons:redstone",
			"mcl_core:diamondblock",
			"mcl_core:diamond",
		})
		core_engine = (#engine_alts > 1 and engine_alts) or (#engine_alts == 1 and engine_alts[1]) or metal_block
	else
		metal_ingot = stryker.resolve_item({
			"supavoxel:iron_ingot", "supavoxel:steel_ingot", "sv_core:iron_ingot",
			"sv_core:steel_ingot", "sv_ores:iron_ingot", "mcl_core:iron_ingot", "default:steel_ingot",
		}) or stryker.find_item_by_patterns(
			{"iron_ingot", "steel_ingot", "ingot_iron", "ingot_steel"},
			{"block", "nugget", "door", "fence", "stair", "slab", "bucket", "armor", "sword", "pick", "axe", "shovel"}
		) or stryker.resolve_item({"group:metal"})

		metal_block = stryker.resolve_item({
			"supavoxel:iron_block", "supavoxel:ironblock", "supavoxel:steel_block",
			"sv_core:iron_block", "mcl_core:ironblock", "mcl_core:iron_block", "default:steelblock",
		}) or stryker.find_item_by_patterns(
			{"ironblock", "iron_block", "steelblock", "steel_block"},
			{"stair", "slab", "wall", "fence", "door", "trapdoor", "bar"}
		) or metal_ingot

		gunpowder_or_tnt = stryker.resolve_item({
			"mcl_mobitems:gunpowder", "supavoxel:gunpowder", "sv_core:gunpowder",
			"tnt:gunpowder", "mcl_tnt:tnt", "sv_tnt:tnt", "tnt:tnt", "mcl_core:coal_lump", "default:coal_lump",
		}) or stryker.find_item_by_patterns(
			{"gunpowder", ":tnt", "coal_lump", ":coal"},
			{"block", "ore", "stone", "deepslate", "torch"}
		) or stryker.resolve_item({"group:coal"})

		copper_or_gold = stryker.resolve_item({
			"mcl_copper:copper_ingot", "mcl_core:gold_ingot", "supavoxel:copper_ingot",
			"sv_core:copper_ingot", "default:copper_ingot", "default:gold_ingot",
		}) or metal_ingot

		optic_glass = stryker.resolve_item({
			"mcl_core:glass", "supavoxel:glass", "sv_core:glass", "default:glass",
		}) or stryker.resolve_item({"group:glass"}) or metal_ingot

		tire_coal = stryker.resolve_item({
			"mcl_core:coalblock", "default:coalblock", "supavoxel:coal_block", "mcl_core:coal_lump", "default:coal_lump",
		}) or stryker.resolve_item({"group:coal"}) or metal_ingot

		local sv_alts = stryker.resolve_all_items({
			"mcl_redstone:redstone_block", "mesecons_torch:redstoneblock",
			"default:mese_block", "mcl_redstone:redstone", "default:diamond",
		})
		core_engine = (#sv_alts > 1 and sv_alts) or (#sv_alts == 1 and sv_alts[1]) or metal_block
	end

	-- .50 Cal Ammo Box (3x3)
	if metal_ingot then
		local filler = gunpowder_or_tnt or copper_or_gold
		core.register_craft({
			output = "stryker:ammo_box 2",
			recipe = {
				{copper_or_gold, filler, copper_or_gold},
				{metal_ingot, filler, metal_ingot},
				{metal_ingot, metal_ingot, metal_ingot},
			},
		})
	end

	-- 40mm Grenade Box (3x3)
	if metal_ingot then
		local explosive = gunpowder_or_tnt or copper_or_gold
		core.register_craft({
			output = "stryker:grenade_box 2",
			recipe = {
				{explosive, copper_or_gold, explosive},
				{metal_ingot, explosive, metal_ingot},
				{metal_ingot, metal_ingot, metal_ingot},
			},
		})
	end

	-- Register Stryker 8x8 EXCLUSIVELY on the 4x4 Military Vehicle Workbench!
	if military_vehicle_bench and military_vehicle_bench.register_recipe and metal_ingot and metal_block then
		military_vehicle_bench.register_recipe({
			output = "stryker:vehicle",
			label = S("Stryker 8x8 IFV (4x4 Assembly)"),
			recipe = {
				{optic_glass, metal_ingot, "stryker:ammo_box", "stryker:grenade_box"},
				{metal_block, core_engine, metal_block, metal_ingot},
				{metal_block, "military_fuel:jerrycan", metal_block, metal_block},
				{tire_coal, tire_coal, tire_coal, tire_coal},
			},
		})

		if gunpowder_or_tnt then
			military_vehicle_bench.register_recipe({
				output = "stryker:grenade_box 4",
				recipe = {
					{"", copper_or_gold, copper_or_gold, ""},
					{metal_ingot, gunpowder_or_tnt, gunpowder_or_tnt, metal_ingot},
					{metal_ingot, gunpowder_or_tnt, gunpowder_or_tnt, metal_ingot},
					{metal_ingot, metal_ingot, metal_ingot, metal_ingot},
				},
			})
			military_vehicle_bench.register_recipe({
				output = "stryker:ammo_box 4",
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
