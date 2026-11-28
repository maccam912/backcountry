-- Actual storage nodes, a camper, and the same load callback used for old camps.
return function(check, player, pos)
	local clock, home = bc.clock, player:get_pos()
	local cache_pos = vector.offset(pos, 2, 0, 0)
	local cache = core.registered_nodes["bc:food_cache"]
	local basket = core.registered_nodes["bc:basket"]
	local load_stores
	for _, lbm in ipairs(core.registered_lbms) do
		if lbm.name == "bc:stored_provisions" then load_stores = lbm.action end
	end
	for x = -2, 3 do for z = -2, 2 do for y = -1, 3 do
		core.set_node(vector.offset(pos, x, y, z), {name = y == -1 and "bc:dirt" or "air"})
	end end end
	local recipe = bc.recipe_by_id.food_cache
	local crafted = core.get_craft_result({method = "normal", width = 2,
		items = {"bc:basket", "bc:rock", "bc:rock", "bc:rock"}}).item
	check(bc.recipe_known({p = {crafted = {}, notes = {}, items = {}}}, recipe)
		and crafted:get_name() == "bc:food_cache", "a new camper cannot craft the cache")
	player:set_pos(vector.offset(pos, -1, -0.4, 0))
	local placed = cache.on_place(crafted, player,
		{type = "node", under = vector.offset(cache_pos, 0, -1, 0), above = cache_pos})
	check(placed:is_empty() and core.get_node(cache_pos).name == "bc:food_cache", "cache did not place")
	local cinv = core.get_meta(cache_pos):get_inventory()
	cinv:set_stack("main", 1, "bc:meat_dried 4")
	cinv:set_stack("main", 2, "bc:fish_raw 2")
	check(cinv:get_size("main") == 6 and core.get_node_timer(cache_pos):is_started(), "cache storage not initialized")

	core.set_node(pos, {name = "bc:basket"})
	local meta = core.get_meta(pos)
	local inv = meta:get_inventory()
	inv:set_stack("main", 1, "bc:hatchet")
	inv:set_stack("main", 2, "bc:meat_dried 4")
	-- A pre-update basket only has the old inventory, timer and formspec.
	meta:set_string("formspec", "old basket")
	bc.clock = bc.clock + 48
	load_stores(pos, core.get_node(pos))
	check(meta:get_string("formspec"):find("scavengers", 1, true) and inv:contains_item("main", "bc:meat_dried 4"),
		"old basket lost food before its owner could see the warning")
	local grace = meta:get_float("raid_hours")
	check(grace >= 6 and grace <= 12, "old basket did not get a fresh grace period")
	basket.on_metadata_inventory_put(pos, "main", 1, ItemStack("bc:hatchet"), player)
	check(meta:get_float("raid_hours") == grace, "moving supplies rerolled the raid clock")
	bc.clock = bc.clock + 24
	basket.on_timer(pos)
	check(inv:contains_item("main", "bc:meat_dried 4") and meta:get_float("raid_hours") == grace,
		"scavengers approached a basket guarded by an awake player")
	player:set_pos(vector.offset(pos, -14, 0, 0))
	bc.clock = bc.clock + 5
	basket.on_timer(pos)
	check(inv:contains_item("main", "bc:meat_dried 4"), "scavengers took food during a short trip")
	-- Finish a long trip with the camper standing beside the returning mapblock.
	player:set_pos(vector.offset(pos, -1, -0.4, 0))
	bc.clock = bc.clock + 36
	load_stores(pos, core.get_node(pos))
	local clue = meta:get_string("raid_sign")
	check(inv:contains_item("main", "bc:meat_dried 3") and not inv:contains_item("main", "bc:meat_dried 4")
		and inv:contains_item("main", "bc:hatchet"), "extended absence cost the wrong supplies")
	check(clue:find("Dried Meat", 1, true) and meta:get_string("infotext"):find(clue, 1, true)
		and meta:get_string("formspec"):find(clue, 1, true), "basket did not tell the returning camper what was taken")
	bc.clock = bc.clock + 24 * 365 * 100
	load_stores(pos, core.get_node(pos))
	load_stores(cache_pos, core.get_node(cache_pos))
	check(inv:contains_item("main", "bc:meat_dried 3") and meta:get_string("raid_sign") == clue,
		"unseen raid repeated or its sign disappeared across loads")
	check(cinv:contains_item("main", "bc:meat_dried 4") and cinv:contains_item("main", "bc:meat_spoiled 2"),
		"cache failed to protect dried food or preserve ordinary fish spoilage")
	check(cinv:remove_item("main", "bc:meat_dried 4"):get_count() == 4, "cached provisions could not be retrieved")

	inv:set_stack("main", 2, "bc:pot_stew")
	basket.on_metadata_inventory_put(pos, "main", 2, ItemStack("bc:pot_stew"), player)
	-- Suppress unrelated random spoilage while checking the return pot and serving.
	meta:set_float("raid_hours", 0)
	meta:set_float("last", bc.clock - 0.125)
	local st = bc.state(player)
	local spoil_chance = bc.sim.spoil_chance
	bc.sim.spoil_chance = function() return 0 end
	st.sleeping = {pos = player:get_pos()}
	basket.on_timer(pos)
	st.sleeping = nil
	bc.sim.spoil_chance = spoil_chance
	check(inv:contains_item("main", "bc:pot_stew_last") and not inv:contains_item("main", "bc:pot_stew"),
		"a sleeping camper deterred the visitor or a raid took an entire two-serving pot")
	inv:set_stack("main", 2, "bc:meat_dried 3")
	basket.on_metadata_inventory_put(pos, "main", 2, ItemStack("bc:meat_dried 3"), player)
	for x = -1, 1 do for z = -1, 1 do for y = 0, 2 do
		if x ~= 0 or z ~= 0 or y == 2 then
			core.set_node(vector.offset(pos, x, y, z), {name = "bc:wattle"})
		end
	end end end
	player:set_pos(vector.offset(pos, -14, 0, 0))
	bc.clock = bc.clock + 24
	basket.on_timer(pos)
	check(inv:contains_item("main", "bc:meat_dried 3") and meta:get_string("raid_sign") == "",
		"scavengers got inside a closed shelter")
	for x = -1, 1 do for z = -1, 1 do for y = 0, 2 do
		core.remove_node(vector.offset(pos, x, y, z))
	end end end
	core.remove_node(cache_pos)
	bc.clock = clock
	player:set_pos(home)
end
