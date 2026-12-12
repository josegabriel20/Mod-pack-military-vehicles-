-- military_fuel/init.lua
-- Independent fuel dependency mod for military vehicles (EN/ES)
-- Compatible with Minetest Game, Supavoxel, and Mineclonia

local S = core.get_translator("military_fuel")

military_fuel = {
	registered_fuels = {},
}

local function resolve_alias(itemname)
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

function military_fuel.resolve_item(candidates)
	for _, itemname in ipairs(candidates) do
		if itemname:sub(1, 6) == "group:" then
			if group_has_items(itemname:sub(7)) then
				return itemname
			end
		else
			local resolved = resolve_alias(itemname)
			if resolved ~= "" and core.registered_items[resolved] then
				return resolved
			end
		end
	end
	return nil
end

function military_fuel.register_fuel_item(itemname, amount)
	military_fuel.registered_fuels[itemname] = amount
end

function military_fuel.get_fuel_value(itemname)
	return military_fuel.registered_fuels[itemname] or 0
end

function military_fuel.is_fuel_item(itemname)
	return (military_fuel.registered_fuels[itemname] or 0) > 0
end

-- Register Refined Military Fuel
core.register_craftitem("military_fuel:refined_fuel", {
	description = S("Refined Military Fuel (+@1 Fuel)", 15) .. "\n" ..
		S("Refined hydrocarbon fuel for armored vehicles."),
	inventory_image = "military_fuel_refined.png",
	stack_max = 64,
	groups = {military_fuel = 1},
})

military_fuel.register_fuel_item("military_fuel:refined_fuel", 15)

-- Register Military Gasoline Jerrycan
core.register_craftitem("military_fuel:jerrycan", {
	description = S("Military Gasoline Jerrycan (+@1 Fuel)", 50) .. "\n" ..
		S("High-octane military gasoline canister for tanks and armored vehicles."),
	inventory_image = "military_fuel_jerrycan.png",
	stack_max = 16,
	groups = {military_fuel = 1},
})

military_fuel.register_fuel_item("military_fuel:jerrycan", 50)

-- Furnace fuel compatibility
core.register_craft({
	type = "fuel",
	recipe = "military_fuel:refined_fuel",
	burntime = 25,
})

core.register_craft({
	type = "fuel",
	recipe = "military_fuel:jerrycan",
	burntime = 85,
})

-- Adaptive crafting recipes registered after all base game mods load
core.register_on_mods_loaded(function()
	local coal = military_fuel.resolve_item({
		"default:coal_lump",
		"mcl_core:coal_lump",
		"mcl_core:charcoal_lump",
		"supavoxel:coal",
		"sv_core:coal",
		"group:coal",
	})

	local metal = military_fuel.resolve_item({
		"default:steel_ingot",
		"mcl_core:iron_ingot",
		"supavoxel:iron_ingot",
		"supavoxel:steel_ingot",
		"sv_core:iron_ingot",
		"sv_core:steel_ingot",
		"default:tin_ingot",
		"group:metal",
	})

	local red_dye = military_fuel.resolve_item({
		"dye:red",
		"mcl_dye:red",
		"supavoxel:red_dye",
		"group:dye",
	})

	local torch_or_fire = military_fuel.resolve_item({
		"default:torch",
		"mcl_torches:torch",
		"supavoxel:torch",
		"sv_core:torch",
		"group:coal",
	})

	-- Craft refined fuel from coal + torch/coal
	if coal then
		local catalyst = torch_or_fire or coal
		core.register_craft({
			output = "military_fuel:refined_fuel 2",
			recipe = {
				{coal, catalyst},
				{coal, coal},
			},
		})
	end

	-- Craft jerrycan from metal casing + refined fuel (+ optional red dye)
	if metal then
		if red_dye then
			core.register_craft({
				output = "military_fuel:jerrycan",
				recipe = {
					{metal, red_dye, metal},
					{metal, "military_fuel:refined_fuel", metal},
					{metal, "military_fuel:refined_fuel", metal},
				},
			})
		end
		-- Fallback recipe without dye so it always works across any game
		core.register_craft({
			output = "military_fuel:jerrycan",
			recipe = {
				{metal, "", metal},
				{metal, "military_fuel:refined_fuel", metal},
				{metal, "military_fuel:refined_fuel", metal},
			},
		})
	else
		-- Ultra-safe fallback for minimal/custom games
		core.register_craft({
			output = "military_fuel:jerrycan",
			recipe = {
				{"military_fuel:refined_fuel", "military_fuel:refined_fuel"},
				{"military_fuel:refined_fuel", "military_fuel:refined_fuel"},
			},
		})
	end
end)
