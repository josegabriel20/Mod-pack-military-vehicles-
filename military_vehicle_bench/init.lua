-- military_vehicle_bench/init.lua
-- Independent 4x4 Military Vehicle Workbench dependency mod (EN/ES)
-- Empty global recipe registry populated dynamically by external military vehicle mods.
-- Compatible with Minetest Game, Supavoxel, and Mineclonia.

local S = core.get_translator("military_vehicle_bench")
local F = core.formspec_escape

-- Global shared recipe table (vehicle mods can call register_recipe or insert directly)
military_vehicle_bench_recipes = military_vehicle_bench_recipes or {}
military_vehicle_bench = military_vehicle_bench or {}
military_vehicle_bench.recipes = military_vehicle_bench.recipes or military_vehicle_bench_recipes
military_vehicle_bench_recipes = military_vehicle_bench.recipes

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

local function resolve_item(candidates)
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

local function is_valid_ingredient(ing)
	if type(ing) == "table" then
		for _, alt in ipairs(ing) do
			if is_valid_ingredient(alt) then
				return true
			end
		end
		return false
	end
	if type(ing) ~= "string" or ing == "" then
		return true
	end
	if ing:sub(1, 6) == "group:" then
		return group_has_items(ing:sub(7))
	end
	local resolved = resolve_alias(ing)
	return resolved ~= "" and core.registered_items[resolved] ~= nil
end

local function normalize_grid(rec)
	if type(rec) ~= "table" then
		return nil
	end
	if type(rec.recipe) == "table" then
		local out = {}
		for r = 1, 4 do
			local row = rec.recipe[r]
			for c = 1, 4 do
				local val = (type(row) == "table" and row[c]) or ""
				out[(r - 1) * 4 + c] = val
			end
		end
		rec.grid = out
		return out
	end
	if type(rec.grid) == "table" then
		local out = {}
		for i = 1, 16 do
			out[i] = rec.grid[i] or ""
		end
		return out
	end
	return nil
end

local function get_valid_recipes()
	local list = {}
	local raw = military_vehicle_bench.recipes
	if type(raw) ~= "table" then
		return list
	end
	for _, rec in ipairs(raw) do
		if type(rec) == "table" and type(rec.output) == "string" and rec.output ~= "" then
			local grid = normalize_grid(rec)
			if grid then
				local out_name = resolve_alias(ItemStack(rec.output):get_name())
				if out_name ~= "" and core.registered_items[out_name] then
					table.insert(list, rec)
				end
			end
		end
	end
	return list
end

local function matches_single(itemname, required)
	if not required or required == "" then
		return false
	end
	if required:sub(1, 6) == "group:" then
		local grp = required:sub(7)
		return core.get_item_group(itemname, grp) > 0
	end
	return resolve_alias(itemname) == resolve_alias(required)
end

local function matches_ingredient(stack, required)
	if type(required) == "table" then
		if #required == 0 then
			return stack:is_empty()
		end
		if stack:is_empty() then
			return false
		end
		local itemname = stack:get_name()
		for _, alt in ipairs(required) do
			if matches_single(itemname, alt) then
				return true
			end
		end
		return false
	end
	if not required or required == "" then
		return stack:is_empty()
	end
	if stack:is_empty() then
		return false
	end
	return matches_single(stack:get_name(), required)
end

local function same_ingredient(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) == "table" then
		if #a ~= #b then
			return false
		end
		for i = 1, #a do
			if a[i] ~= b[i] then
				return false
			end
		end
		return true
	end
	return a == b
end

-- Public API for vehicle mods to inject 4x4 recipes into the global workbench list
function military_vehicle_bench.register_recipe(def)
	if type(def) ~= "table" or type(def.output) ~= "string" or def.output == "" then
		return false
	end
	local grid = normalize_grid(def)
	if not grid then
		return false
	end

	local entry = {
		output = def.output,
		recipe = def.recipe,
		grid = grid,
		label = def.label,
		mod = def.mod or (core.get_current_modname and core.get_current_modname()) or nil,
	}

	-- Avoid duplicate entries if re-registered with the exact same output & grid
	for idx, existing in ipairs(military_vehicle_bench.recipes) do
		if type(existing) == "table" and existing.output == entry.output then
			local eg = normalize_grid(existing)
			if eg then
				local same = true
				for i = 1, 16 do
					if not same_ingredient(eg[i], grid[i]) then
						same = false
						break
					end
				end
				if same then
					military_vehicle_bench.recipes[idx] = entry
					return true
				end
			end
		end
	end

	table.insert(military_vehicle_bench.recipes, entry)
	return true
end

local function ensure_bench_inv(pos)
	local meta = core.get_meta(pos)
	local inv = meta:get_inventory()
	if inv:get_size("craft") ~= 16 then
		inv:set_size("craft", 16)
	end
	if inv:get_size("output") ~= 1 then
		inv:set_size("output", 1)
	end
	return inv
end

local function find_matching_recipe(inv)
	local craft_list = inv:get_list("craft")
	if not craft_list or #craft_list < 16 then
		return nil
	end
	for _, rec in ipairs(get_valid_recipes()) do
		local grid = normalize_grid(rec)
		if grid then
			local ok = true
			for i = 1, 16 do
				if not matches_ingredient(craft_list[i], grid[i]) then
					ok = false
					break
				end
			end
			if ok then
				return rec
			end
		end
	end
	return nil
end

local function update_output(pos)
	local inv = ensure_bench_inv(pos)
	local rec = find_matching_recipe(inv)
	if rec then
		inv:set_stack("output", 1, ItemStack(rec.output))
	else
		inv:set_stack("output", 1, ItemStack(""))
	end
end

local function get_display_item_for_ing(ing)
	if not ing or ing == "" then
		return nil
	end
	if type(ing) == "table" then
		for _, alt in ipairs(ing) do
			local d = get_display_item_for_ing(alt)
			if d then
				return d
			end
		end
		return nil
	end
	if ing:sub(1, 6) == "group:" then
		local grp = ing:sub(7)
		local matches = {}
		for name, def in pairs(core.registered_items) do
			if def and def.groups and (def.groups[grp] or 0) > 0 then
				local hidden = (def.groups.not_in_creative_inventory or 0) > 0
				if not hidden then
					table.insert(matches, name)
				end
			end
		end
		if #matches == 0 then
			for name, def in pairs(core.registered_items) do
				if def and def.groups and (def.groups[grp] or 0) > 0 then
					table.insert(matches, name)
				end
			end
		end
		if #matches > 0 then
			table.sort(matches, function(a, b)
				if #a ~= #b then
					return #a < #b
				end
				return a < b
			end)
			return matches[1]
		end
		return nil
	end
	local resolved = resolve_alias(ing)
	if resolved ~= "" and core.registered_items[resolved] then
		return resolved
	end
	return nil
end

local function get_item_label(itemname)
	if type(itemname) == "table" then
		local disp = get_display_item_for_ing(itemname)
		if disp then
			return get_item_label(disp)
		end
		return itemname[1] and get_item_label(itemname[1]) or S("Empty")
	end
	if not itemname or itemname == "" then
		return S("Empty")
	end
	if itemname:sub(1, 6) == "group:" then
		return S("Group: @1", itemname:sub(7))
	end
	local resolved = resolve_alias(itemname)
	local def = core.registered_items[resolved]
	if def and def.description and def.description ~= "" then
		local first_line = def.description:match("^([^\n]+)") or def.description
		return first_line
	end
	return resolved ~= "" and resolved or itemname
end

local function get_recipe_title(rec)
	local out_stack = ItemStack(rec.output)
	local base = rec.label or get_item_label(out_stack:get_name())
	local cnt = out_stack:get_count()
	if cnt > 1 and not rec.label then
		return base .. " x" .. tostring(cnt)
	end
	return base
end

local function build_bench_formspec(pos, player, guide_open, guide_idx, selected_ing)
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

	local recipes = get_valid_recipes()
	local count = #recipes

	local fs = {
		"formspec_version[6]",
		string.format("size[%.2f,%.2f]", w, h),
		"bgcolor[#151815EE;true]",
		"box[0,0;" .. w .. ",0.9;#2D3326FF]",
		string.format("label[0.35,0.45;%s]", F(S("Military Vehicle Workbench (4x4)"))),
	}

	if guide_open then
		table.insert(fs, string.format("button[%.2f,0.15;3.3,0.6;toggle_guide;%s]",
			w - 3.55, F(S("Hide Recipes"))))

		if count == 0 then
			table.insert(fs, string.format("box[0.4,1.35;%.2f,4.9;#1E221EFF]", w - 0.8))
			table.insert(fs, string.format("label[0.75,2.7;%s]",
				F(S("No recipes available yet."))))
			table.insert(fs, string.format("label[0.75,3.35;%s]",
				F(S("Install compatible military vehicle mods to add 4x4 crafting recipes here."))))
		else
			local idx = math.max(1, math.min(guide_idx or 1, count))
			local rec = recipes[idx]
			local grid = normalize_grid(rec) or {}
			local out_stack = ItemStack(rec.output)
			local title = get_recipe_title(rec)

			table.insert(fs, string.format("label[0.35,1.22;%s]",
				F(S("Available Recipes (@1)", count))))

			local list_entries = {}
			for i, r in ipairs(recipes) do
				table.insert(list_entries, F(i .. ". " .. get_recipe_title(r)))
			end
			table.insert(fs, string.format("textlist[0.35,1.45;3.85,4.0;recipe_list;%s;%d;false]",
				table.concat(list_entries, ","), idx))
			table.insert(fs, string.format("button[0.35,5.6;1.85,0.65;guide_prev;%s]", F(S("Prev"))))
			table.insert(fs, string.format("button[2.35,5.6;1.85,0.65;guide_next;%s]", F(S("Next"))))

			table.insert(fs, string.format("label[4.55,1.22;%s]",
				F(S("Recipe @1 / @2: @3", idx, count, title))))

			for r = 1, 4 do
				for c = 1, 4 do
					local slot_idx = (r - 1) * 4 + c
					local ing = grid[slot_idx]
					local sx = 4.55 + (c - 1) * 1.0
					local sy = 1.48 + (r - 1) * 1.0
					local box_col = (selected_ing == slot_idx) and "#4E5B3EFF" or "#252924FF"
					table.insert(fs, string.format("box[%.2f,%.2f;0.92,0.92;%s]", sx, sy, box_col))
					if ing and ing ~= "" then
						local disp = get_display_item_for_ing(ing)
						if disp then
							table.insert(fs, string.format("item_image_button[%.2f,%.2f;0.92,0.92;%s;ing_%d;]",
								sx, sy, F(disp), slot_idx))
						else
							table.insert(fs, string.format("button[%.2f,%.2f;0.92,0.92;ing_%d;?]",
								sx, sy, slot_idx))
						end
						table.insert(fs, string.format("tooltip[%.2f,%.2f;0.92,0.92;%s]",
							sx, sy, F(get_item_label(ing))))
					end
				end
			end

			table.insert(fs, "label[8.75,3.35;==>]")
			table.insert(fs, "box[9.55,2.8;1.25,1.25;#3B3522FF]")
			table.insert(fs, string.format("item_image[9.62,2.87;1.1,1.1;%s]", F(out_stack:get_name())))
			if out_stack:get_count() > 1 then
				table.insert(fs, string.format("label[10.35,3.82;x%d]", out_stack:get_count()))
			end
			table.insert(fs, string.format("tooltip[9.55,2.8;1.25,1.25;%s]",
				F(get_item_label(out_stack:get_name()))))

			local ing_text
			if selected_ing and grid[selected_ing] and grid[selected_ing] ~= "" then
				ing_text = S("Ingredient: @1", get_item_label(grid[selected_ing]))
			else
				ing_text = S("Tap any ingredient slot to view its name.")
			end
			table.insert(fs, string.format("label[4.55,5.88;%s]", F(ing_text)))
		end
	else
		table.insert(fs, string.format("button[%.2f,0.15;3.3,0.6;toggle_guide;%s]",
			w - 3.55, F(S("Show Recipes (@1)", count))))
		table.insert(fs, string.format("label[0.45,1.2;%s]", F(S("4x4 Assembly Grid"))))
		table.insert(fs, string.format("label[6.9,1.2;%s]", F(S("Output"))))
		table.insert(fs, string.format("list[nodemeta:%s;craft;0.45,1.45;4,4;]", pos_str))
		table.insert(fs, "label[5.75,3.55;==>]")
		table.insert(fs, "box[6.8,3.1;1.2,1.2;#3D3422FF]")
		table.insert(fs, string.format("list[nodemeta:%s;output;6.9,3.2;1,1;]", pos_str))
	end

	local inv_x = (w - inv_w) / 2
	table.insert(fs, string.format("list[current_player;main;%.2f,%.2f;%d,%d;]", inv_x, inv_y, cols, rows))
	if not guide_open then
		table.insert(fs, string.format("listring[nodemeta:%s;output]", pos_str))
		table.insert(fs, "listring[current_player;main]")
		table.insert(fs, string.format("listring[nodemeta:%s;craft]", pos_str))
		table.insert(fs, "listring[current_player;main]")
	end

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
		ensure_bench_inv(pos)
	end,

	on_rightclick = function(pos, node, clicker)
		if not clicker or not clicker:is_player() then
			return
		end
		ensure_bench_inv(pos)
		update_output(pos)
		local pname = clicker:get_player_name()
		bench_contexts[pname] = {
			pos = vector.new(pos),
			guide = false,
			idx = 1,
			selected_ing = nil,
		}
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(pos, clicker, false, 1, nil))
	end,

	can_dig = function(pos, player)
		local inv = ensure_bench_inv(pos)
		return inv:is_empty("craft")
	end,

	allow_metadata_inventory_put = function(pos, listname, index, stack, player)
		if player and player:is_player() and core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		if listname == "output" then
			return 0
		end
		return stack:get_count()
	end,

	allow_metadata_inventory_move = function(pos, from_list, from_index, to_list, to_index, count, player)
		if player and player:is_player() and core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		if to_list == "output" then
			return 0
		end
		return count
	end,

	allow_metadata_inventory_take = function(pos, listname, index, stack, player)
		if player and player:is_player() and core.is_protected(pos, player:get_player_name()) then
			return 0
		end
		if listname == "output" then
			local inv = ensure_bench_inv(pos)
			local cur = inv:get_stack("output", 1)
			if cur:is_empty() or stack:get_count() < cur:get_count() then
				return 0
			end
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
		if listname == "output" and stack and not stack:is_empty() then
			local inv = ensure_bench_inv(pos)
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

	local count = math.max(1, #get_valid_recipes())
	local refresh = false

	if fields.toggle_guide then
		ctx.guide = not ctx.guide
		ctx.selected_ing = nil
		if not ctx.guide then
			update_output(ctx.pos)
		end
		refresh = true
	elseif fields.guide_prev then
		ctx.idx = ((ctx.idx - 2) % count) + 1
		ctx.selected_ing = nil
		refresh = true
	elseif fields.guide_next then
		ctx.idx = (ctx.idx % count) + 1
		ctx.selected_ing = nil
		refresh = true
	elseif fields.recipe_list then
		local ev = core.explode_textlist_event(fields.recipe_list)
		if ev and (ev.type == "CHG" or ev.type == "DCL") and ev.index then
			ctx.idx = math.max(1, math.min(ev.index, count))
			ctx.selected_ing = nil
			refresh = true
		end
	else
		for i = 1, 16 do
			if fields["ing_" .. i] then
				ctx.selected_ing = i
				refresh = true
				break
			end
		end
	end

	if refresh then
		core.show_formspec(pname, "military_vehicle_bench:ui",
			build_bench_formspec(ctx.pos, player, ctx.guide, ctx.idx, ctx.selected_ing))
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
		"supavoxel:steel_ingot",
		"sv_core:iron_ingot",
		"sv_core:steel_ingot",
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
		"mcl_redstone:redstone",
		"mesecons:redstone",
		"mcl_redstone:redstone_block",
		"mesecons_torch:redstoneblock",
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
