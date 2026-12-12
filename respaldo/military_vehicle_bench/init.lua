-- military_vehicle_bench/init.lua
-- Independent 4x4 Military Vehicle Workbench dependency mod (EN/ES)
-- Compatible with Minetest Game, Supavoxel, and Mineclonia

local S = core.get_translator("military_vehicle_bench")
local F = core.formspec_escape

military_vehicle_bench = {
	recipes = {},
}

local function resolve_item(candidates)
	for _, itemname in ipairs(candidates) do
		if itemname:sub(1, 6) == "group:" or core.registered_items[itemname] then
			return itemname
		end
	end
	return nil
end

local function matches_ingredient(stack, required)
	if not required or required == "" then
		return stack:is_empty()
	end
	if stack:is_empty() then
		return false
	end
	local itemname = stack:get_name()
	if required:sub(1, 6) == "group:" then
		local grp = required:sub(7)
		return core.get_item_group(itemname, grp) > 0
	end
	return itemname == required
end

function military_vehicle_bench.register_recipe(def)
	if not def or not def.output or not def.recipe then
		return
	end
	local grid = {}
	for r = 1, 4 do
		local row = def.recipe[r] or {}
		for c = 1, 4 do
			grid[(r - 1) * 4 + c] = row[c] or ""
		end
	end
	table.insert(military_vehicle_bench.recipes, {
		output = def.output,
		grid = grid,
		label = def.label,
	})
end

local function find_matching_recipe(inv)
	local craft_list = inv:get_list("craft")
	if not craft_list or #craft_list < 16 then
		return nil
	end
	for _, rec in ipairs(military_vehicle_bench.recipes) do
		local ok = true
		for i = 1, 16 do
			if not matches_ingredient(craft_list[i], rec.grid[i]) then
				ok = false
				break
			end
		end
		if ok then
			return rec
		end
	end
	return nil
end

local function update_output(pos)
	local meta = core.get_meta(pos)
	local inv = meta:get_inventory()
	local rec = find_matching_recipe(inv)
	if rec then
		inv:set_stack("output", 1, ItemStack(rec.output))
	else
		inv:set_stack("output", 1, ItemStack(""))
	end
end

local function get_item_label(itemname)
	if not itemname or itemname == "" then
		return S("Empty")
	end
	if itemname:sub(1, 6) == "group:" then
		return S("Group: @1", itemname:sub(7))
	end
	local def = core.registered_items[itemname]
	if def and def.description and def.description ~= "" then
		local first_line = def.description:match("^([^\n]+)") or def.description
		return first_line
	end
	return itemname
end

local function build_bench_formspec(pos, player, guide_open, guide_idx)
	local inv_size = 32
	if player and player:is_player() then
		inv_size = player:get_inventory():get_size("main") or 32
	end
	local cols = (inv_size == 36) and 9 or 8
	local rows = math.max(4, math.ceil(inv_size / cols))
	local inv_w = cols * 1.25 - 0.25
	local w = math.max(11.6, inv_w + 0.8)
	local inv_y = 6.75
	local h = inv_y + rows * 1.25 + 0.2
	local pos_str = pos.x .. "," .. pos.y .. "," .. pos.z

	local fs = {
		"formspec_version[6]",
		string.format("size[%.2f,%.2f]", w, h),
		"bgcolor[#151815EE;true]",
		"box[0,0;" .. w .. ",0.9;#2D3326FF]",
		string.format("label[0.35,0.45;%s]", F(S("Military Vehicle Workbench (4x4)"))),
	}

	if guide_open then
		local count = #military_vehicle_bench.recipes
		local idx = math.max(1, math.min(guide_idx or 1, math.max(1, count)))
		table.insert(fs, string.format("button[%.2f,0.15;2.2,0.6;toggle_guide;%s]", w - 2.45, F(S("Close Guide"))))

		if count == 0 then
			table.insert(fs, string.format("label[0.5,2.2;%s]", F(S("No 4x4 vehicle recipes registered."))))
		else
			local rec = military_vehicle_bench.recipes[idx]
			local out_stack = ItemStack(rec.output)
			local title = rec.label or get_item_label(out_stack:get_name())
			table.insert(fs, string.format("label[0.4,1.35;%s]", F(S("Recipe @1 / @2: @3", idx, count, title))))
			table.insert(fs, string.format("button[0.4,1.7;1.6,0.65;guide_prev;%s]", F(S("Prev"))))
			table.insert(fs, string.format("button[2.1,1.7;1.6,0.65;guide_next;%s]", F(S("Next"))))

			for r = 1, 4 do
				for c = 1, 4 do
					local ing = rec.grid[(r - 1) * 4 + c]
					local sx = 0.6 + (c - 1) * 1.05
					local sy = 2.55 + (r - 1) * 1.05
					table.insert(fs, string.format("box[%.2f,%.2f;0.95,0.95;#252924FF]", sx, sy))
					if ing and ing ~= "" then
						if ing:sub(1, 6) == "group:" then
							local grp = ing:sub(7)
							local sample = nil
							for name, def in pairs(core.registered_items) do
								if def.groups and (def.groups[grp] or 0) > 0 then
									sample = name
									break
								end
							end
							if sample then
								table.insert(fs, string.format("item_image[%.2f,%.2f;0.9,0.9;%s]", sx + 0.02, sy + 0.02, F(sample)))
							end
							table.insert(fs, string.format("tooltip[%.2f,%.2f;0.95,0.95;%s]", sx, sy, F(get_item_label(ing))))
						else
							table.insert(fs, string.format("item_image[%.2f,%.2f;0.9,0.9;%s]", sx + 0.02, sy + 0.02, F(ing)))
							table.insert(fs, string.format("tooltip[%.2f,%.2f;0.95,0.95;%s]", sx, sy, F(get_item_label(ing))))
						end
					end
				end
			end

			table.insert(fs, "label[5.3,4.4;==>]")
			table.insert(fs, "box[6.3,4.0;1.2,1.2;#3B3522FF]")
			table.insert(fs, string.format("item_image[6.35,4.05;1.1,1.1;%s]", F(out_stack:get_name())))
			table.insert(fs, string.format("tooltip[6.3,4.0;1.2,1.2;%s]", F(get_item_label(out_stack:get_name()))))
		end
	else
		table.insert(fs, string.format("button[%.2f,0.15;2.2,0.6;toggle_guide;%s]", w - 2.45, F(S("Recipes"))))
		table.insert(fs, string.format("label[0.45,1.2;%s]", F(S("4x4 Assembly Grid"))))
		table.insert(fs, string.format("label[6.9,1.2;%s]", F(S("Output"))))
		table.insert(fs, string.format("list[nodemeta:%s;craft;0.45,1.45;4,4;]", pos_str))
		table.insert(fs, "label[5.75,3.55;==>]")
		table.insert(fs, "box[6.8,3.1;1.2,1.2;#3D3422FF]")
		table.insert(fs, string.format("list[nodemeta:%s;output;6.9,3.2;1,1;]", pos_str))
	end

	local inv_x = (w - inv_w) / 2
	table.insert(fs, string.format("list[current_player;main;%.2f,%.2f;%d,%d;]", inv_x, inv_y, cols, rows))
	table.insert(fs, string.format("listring[nodemeta:%s;output]", pos_str))
	table.insert(fs, string.format("listring[current_player;main]"))
	table.insert(fs, string.format("listring[nodemeta:%s;craft]", pos_str))
	table.insert(fs, "listring[current_player;main]")

	return table.concat(fs)
end

local bench_contexts = {}

core.register_node("military_vehicle_bench:bench", {
	description = S("Military Vehicle Workbench (4x4)") .. "\n" ..
		S("Place ingredients in the 4x4 grid to assemble military vehicles and ordnance."),
	tiles = {
		"military_vehicle_bench_top.png",
		"military_vehicle_bench_bottom.png",
		"military_vehicle_bench_side.png",
		"military_vehicle_bench_side.png",
		"military_vehicle_bench_side.png",
		"military_vehicle_bench_front.png",
	},
	paramtype2 = "facedir",
	groups = {cracky = 2, oddly_breakable_by_hand = 1, pickaxey = 2, handy = 1},
	_mcl_hardness = 3.0,
	_mcl_blast_resistance = 6.0,

	on_construct = function(pos)
		local meta = core.get_meta(pos)
		meta:set_string("infotext", S("Military Vehicle Workbench (4x4)"))
		local inv = meta:get_inventory()
		inv:set_size("craft", 16)
		inv:set_size("output", 1)
	end,

	on_rightclick = function(pos, node, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		local pname = clicker:get_player_name()
		bench_contexts[pname] = {
			pos = vector.new(pos),
			guide = false,
			idx = 1,
		}
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(pos, clicker, false, 1))
	end,

	can_dig = function(pos, player)
		local inv = core.get_meta(pos):get_inventory()
		return inv:is_empty("craft")
	end,

	allow_metadata_inventory_put = function(pos, listname, index, stack, player)
		if core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		if listname == "output" then
			return 0
		end
		return stack:get_count()
	end,

	allow_metadata_inventory_move = function(pos, from_list, from_index, to_list, to_index, count, player)
		if core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		if to_list == "output" then
			return 0
		end
		return count
	end,

	allow_metadata_inventory_take = function(pos, listname, index, stack, player)
		if core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		return stack:get_count()
	end,

	on_metadata_inventory_put = function(pos)
		update_output(pos)
	end,

	on_metadata_inventory_move = function(pos)
		update_output(pos)
	end,

	on_metadata_inventory_take = function(pos, listname, index, stack, player)
		if listname == "output" then
			local inv = core.get_meta(pos):get_inventory()
			for i = 1, 16 do
				local s = inv:get_stack("craft", i)
				if not s:is_empty() then
					s:take_item(1)
					inv:set_stack("craft", i, s)
				end
			end
		end
		update_output(pos)
	end,
})

core.register_on_player_receive_fields(function(player, formname, fields)
	if formname ~= "military_vehicle_bench:ui" then
		return false
	end
	local pname = player:get_player_name()
	local ctx = bench_contexts[pname]
	if not ctx then
		return true
	end
	if fields.quit then
		bench_contexts[pname] = nil
		return true
	end
	local count = math.max(1, #military_vehicle_bench.recipes)
	if fields.toggle_guide then
		ctx.guide = not ctx.guide
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(ctx.pos, player, ctx.guide, ctx.idx))
	elseif fields.guide_prev then
		ctx.idx = ((ctx.idx - 2) % count) + 1
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(ctx.pos, player, ctx.guide, ctx.idx))
	elseif fields.guide_next then
		ctx.idx = (ctx.idx % count) + 1
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(ctx.pos, player, ctx.guide, ctx.idx))
	end
	return true
end)

core.register_on_leaveplayer(function(player)
	bench_contexts[player:get_player_name()] = nil
end)

-- Adaptive crafting recipe for the 4x4 bench itself
core.register_on_mods_loaded(function()
	local metal = resolve_item({
		"default:steel_ingot",
		"mcl_core:iron_ingot",
		"supavoxel:iron_ingot",
		"sv_core:iron_ingot",
		"group:metal",
	})
	local wood = resolve_item({
		"group:wood",
		"default:wood",
		"mcl_core:wood",
		"group:tree",
	})
	local core_tech = resolve_item({
		"default:mese_crystal",
		"mesecons:redstone",
		"mcl_core:gold_ingot",
		"default:gold_ingot",
		"group:stone",
	})

	if metal and wood then
		local center = core_tech or metal
		core.register_craft({
			output = "military_vehicle_bench:bench",
			recipe = {
				{metal, metal, metal},
				{wood, center, wood},
				{metal, wood, metal},
			},
		})
	elseif wood then
		core.register_craft({
			output = "military_vehicle_bench:bench",
			recipe = {
				{wood, wood, wood},
				{wood, "", wood},
				{wood, wood, wood},
			},
		})
	end
end)
