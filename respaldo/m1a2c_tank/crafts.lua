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

-- Adaptive Recipes across Minetest Game, Supavoxel, and Mineclonia
core.register_on_mods_loaded(function()
	local metal_ingot = m1a2c_tank.resolve_item({
		"default:steel_ingot",
		"mcl_core:iron_ingot",
		"supavoxel:iron_ingot",
		"sv_core:iron_ingot",
		"group:metal",
	})
	local metal_block = m1a2c_tank.resolve_item({
		"default:steelblock",
		"mcl_core:ironblock",
		"supavoxel:iron_block",
		"sv_core:iron_block",
	}) or metal_ingot

	local gunpowder_or_tnt = m1a2c_tank.resolve_item({
		"tnt:gunpowder",
		"mcl_mobitems:gunpowder",
		"supavoxel:gunpowder",
		"tnt:tnt",
		"mcl_tnt:tnt",
		"default:coal_lump",
		"mcl_core:coal_lump",
		"group:coal",
	})

	local copper_or_gold = m1a2c_tank.resolve_item({
		"default:copper_ingot",
		"mcl_core:gold_ingot",
		"default:gold_ingot",
		"supavoxel:gold_ingot",
	}) or metal_ingot

	local optic_glass = m1a2c_tank.resolve_item({
		"default:glass",
		"mcl_core:glass",
		"supavoxel:glass",
		"group:glass",
	}) or metal_ingot

	local core_engine = m1a2c_tank.resolve_item({
		"default:mese_block",
		"default:mese_crystal",
		"mesecons:redstone",
		"mcl_core:redstoneblock",
		"mcl_core:diamond",
		"default:diamond",
	}) or metal_block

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
	end

	-- Register M1A2C Tank 4x4 Recipe EXCLUSIVELY on the Military Vehicle Workbench!
	if military_vehicle_bench and military_vehicle_bench.register_recipe and metal_block then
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
