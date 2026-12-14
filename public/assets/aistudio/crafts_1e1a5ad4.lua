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

-- =========================================================================
-- M18 Smoke Grenade (Throwable & Craftable in 4x4 Military Vehicle Bench)
-- =========================================================================

local function spawn_smoke_cloud(pos)
	stryker.play_sound("stryker_click", pos, 0.9, 28)

	-- Burst waves over 16 seconds to create a dense tactical smoke screen
	for wave = 0, 7 do
		core.after(wave * 2.0, function()
			core.add_particlespawner({
				amount = 28,
				time = 2.0,
				minpos = {x = pos.x - 1.6, y = pos.y + 0.1, z = pos.z - 1.6},
				maxpos = {x = pos.x + 1.6, y = pos.y + 1.2, z = pos.z + 1.6},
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

core.register_entity("stryker:smoke_grenade_entity", {
	initial_properties = {
		physical = true,
		collide_with_objects = false,
		pointable = false,
		visual = "sprite",
		textures = {"stryker_smoke_grenade.png"},
		visual_size = {x = 0.55, y = 0.55},
		collisionbox = {-0.15, -0.15, -0.15, 0.15, 0.15, 0.15},
	},

	age = 0,
	detonated = false,

	on_activate = function(self)
		self.object:set_armor_groups({immortal = 1})
		self.object:set_acceleration({x = 0, y = -9.8, z = 0})
	end,

	on_step = function(self, dtime)
		self.age = self.age + dtime
		local pos = self.object:get_pos()
		if not pos then
			return
		end

		-- Apply ground friction when resting on a block
		local vel = self.object:get_velocity() or {x = 0, y = 0, z = 0}
		local below = core.get_node_or_nil({x = pos.x, y = pos.y - 0.25, z = pos.z})
		local bdef = below and core.registered_nodes[below.name]
		if bdef and bdef.walkable then
			self.object:set_velocity({
				x = vel.x * math.max(0, 1 - 6.0 * dtime),
				y = vel.y,
				z = vel.z * math.max(0, 1 - 6.0 * dtime),
			})
		end

		-- Fuse time: 2.2 seconds before releasing smoke screen
		if not self.detonated and self.age >= 2.2 then
			self.detonated = true
			spawn_smoke_cloud(pos)
			self.object:remove()
		end
	end,
})

local function throw_smoke_grenade(itemstack, user)
	if not user or not user:is_player() then
		return itemstack
	end
	local pos = user:get_pos()
	local props = user:get_properties()
	local eye_h = (props and props.eye_height) or 1.47
	local dir = user:get_look_dir()
	local spawn_pos = {
		x = pos.x + dir.x * 0.8,
		y = pos.y + eye_h + dir.y * 0.5,
		z = pos.z + dir.z * 0.8,
	}

	local obj = core.add_entity(spawn_pos, "stryker:smoke_grenade_entity")
	if obj then
		obj:set_velocity({
			x = dir.x * 16,
			y = dir.y * 16 + 3.2,
			z = dir.z * 16,
		})
		stryker.play_sound("stryker_click", spawn_pos, 0.8, 16)
		if not core.is_creative_enabled(user:get_player_name()) then
			itemstack:take_item()
		end
	end
	return itemstack
end

core.register_craftitem("stryker:smoke_grenade", {
	description = S("M18 Smoke Grenade") .. "\n" ..
		S("Throwable tactical smoke canister. Creates a dense smoke screen for cover."),
	inventory_image = "stryker_smoke_grenade.png",
	stack_max = 16,
	on_use = throw_smoke_grenade,
	on_secondary_use = throw_smoke_grenade,
})

core.register_on_mods_loaded(function()
	if not (military_vehicle_bench and military_vehicle_bench.register_recipe) then
		return
	end

	local metal_ingot = stryker.resolve_item({
		"mcl_core:iron_ingot", "default:steel_ingot", "supavoxel:iron_ingot",
		"sv_core:iron_ingot", "group:metal",
	})
	local gunpowder = stryker.resolve_item({
		"mcl_mobitems:gunpowder", "tnt:gunpowder", "supavoxel:gunpowder",
		"sv_core:gunpowder", "mcl_tnt:tnt", "tnt:tnt",
	})
	local coal = stryker.resolve_item({
		"mcl_core:coal_lump", "default:coal_lump", "supavoxel:coal_lump", "group:coal",
	})
	local dye_or_sand = stryker.resolve_item({
		"group:dye", "mcl_dye:white", "dye:white", "group:sand", "mcl_core:sand", "default:sand",
	}) or coal

	if metal_ingot and coal then
		local core_charge = gunpowder or coal
		military_vehicle_bench.register_recipe({
			output = "stryker:smoke_grenade 4",
			label = S("M18 Smoke Grenades x4 (4x4 Bench)"),
			recipe = {
				{"", metal_ingot, metal_ingot, ""},
				{metal_ingot, dye_or_sand, dye_or_sand, metal_ingot},
				{metal_ingot, core_charge, coal, metal_ingot},
				{"", metal_ingot, metal_ingot, ""},
			},
		})
	end
end)
