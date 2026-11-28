-- A stone and a sharp edge are enough for a first small-game meal.
local function hunt_grouse(player, floor, check, guarded, finish)
	local start = vector.offset(floor, 3, 0.5, 0)
	player:set_pos(start)
	player:set_look_horizontal(0)
	player:set_look_vertical(math.atan((1.6 - 0.22) / 7))
	local bird = bc.spawn_animal("grouse", vector.offset(start, 0, 0, 7)):get_luaentity()
	bird.timer = 3 -- resting, still free to hear, turn and flush
	player:set_wielded_item(ItemStack("bc:rock"))
	local rock = player:get_wielded_item()
	local st = bc.state(player)
	st.throw_at = nil
	player:set_wielded_item(rock:get_definition().on_use(rock, player, {type = "nothing"}))
	check(player:get_wielded_item():is_empty(), "throw did not use the rock")
	core.after(1, function() guarded("small-game hunt", function()
		if check(bird.dead, "a rock aimed at a grouse from seven nodes failed to hit") then
			player:set_pos(vector.offset(bird.object:get_pos(), 1, 0, 0))
			player:set_wielded_item(ItemStack("bc:sharp_stone"))
			st.butcher_at = nil
			bird:on_rightclick(player)
			check(player:get_inventory():contains_item("main", "bc:meat_raw"), "grouse did not give a meal")
		end
		finish()
	end) end)
end

-- Fire at a live deer, then let physics carry both the arrow and the animal.
-- The stone clearing also exercises blood on hard ground.
return function(player, check, note, guarded, finish)
	local floor = vector.offset(vector.round(player:get_pos()), 0, 20, 0)
	local ground = {}
	for x = -24, 24 do for z = -2, 62 do
		ground[#ground + 1] = vector.offset(floor, x, 0, z)
	end end
	core.bulk_set_node(ground, {name = "bc:stone"})
	player:set_pos(vector.offset(floor, 0, 0.5, 0))
	player:set_look_horizontal(0)
	-- Aim at the visible body from the distance a resting deer can be stalked.
	player:set_look_vertical(math.atan((1.6 - 0.83) / 15))
	local here = vector.offset(floor, 0, 0.5, 15)
	local deer = bc.spawn_animal("deer", here)
	local animal = deer:get_luaentity()
	animal.timer = 3
	local function ray_hits(ref, from, to)
		for pt in core.raycast(from, to, true, false) do
			if pt.type == "object" and pt.ref == ref then return true end
		end
		return false
	end
	-- The deer's muzzle sticks out well beyond its physics box. Turn it
	-- broadside and check the same piece of mesh is still pointable.
	local function turn(yaw)
		animal.yaw, animal.think = yaw, 0.5
		animal:on_step(0)
	end
	turn(0)
	check(ray_hits(deer, vector.offset(here, -2, 1.32, 0.72), vector.offset(here, 2, 1.32, 0.72)),
		"front of visible deer is outside its hit area")
	turn(math.pi / 2)
	check(ray_hits(deer, vector.offset(here, -0.72, 1.32, -2), vector.offset(here, -0.72, 1.32, 2)),
		"deer hit area did not turn with the body")
	check(not ray_hits(deer, vector.offset(here, 0, 0.9, 0.8), vector.offset(here, 0, 0.9, 2)),
		"projectile would hit empty space beside broadside deer")
	turn(-math.pi)
	check(ray_hits(deer, vector.offset(here, 0, 0.84, -3), vector.offset(here, 0, 0.74, 1)),
		"shot through the center missed a deer facing the player")
	animal.think = 0
	local st = bc.state(player)
	local inv = player:get_inventory()
	local starter = {p = {crafted = {}, notes = {}, items = {}}}
	check(bc.recipe_known(starter, bc.recipe_by_id.bow) and bc.recipe_known(starter, bc.recipe_by_id.arrow),
		"bow and arrows hidden from a new player")
	local bundle = core.get_craft_result({method = "normal", width = 1, items = {"bc:stick"}}).item
	check(bundle:get_name() == "bc:arrow" and bundle:get_count() == 6, "a stick did not supply six arrows")
	local function craft_one(items)
		return core.get_craft_result({method = "normal", width = 3, items = items}).item
	end
	local cord = craft_one({"bc:grass", "bc:grass", "bc:grass"})
	local fresh_bow = craft_one({"bc:stick", "bc:stick", cord, cord})
	local blade = craft_one({"bc:rock", "bc:rock"})
	check(fresh_bow:get_name() == "bc:bow" and blade:get_name() == "bc:sharp_stone", "starter hunting kit cannot be crafted")
	player:set_wielded_item(fresh_bow)
	inv:add_item("main", bundle)
	st.p.obj.hunt, st.throw_at = nil, nil
	local bow = player:get_wielded_item()
	player:set_wielded_item(bow:get_definition().on_use(bow, player, {type = "nothing"}))
	check(inv:contains_item("main", "bc:arrow 5") and not inv:contains_item("main", "bc:arrow 6"), "shot spent wrong arrow count")

	local function blood_near(at, dist)
		local found = {}
		for _, obj in ipairs(core.get_objects_inside_radius(at, dist)) do
			local e = obj:get_luaentity()
			if e and e.name == "bc:trail_print" and e.blood then found[#found + 1] = e end
		end
		return found
	end
	core.after(1.5, function() guarded("arrow impact", function()
		check(animal.wounded and not animal.dead and animal.state == "flee", "arrow did not wound a fleeing deer")
		local hit = blood_near(here, 3)
		if check(#hit > 0, "no blood where the arrow hit stone") then
			local sign = hit[1]
			local data, at, born = sign:get_staticdata(), sign.object:get_pos(), sign.born
			check(sign.object:get_properties().static_save, "blood trail is lost when its mapblock unloads")
			sign.object:remove()
			local restored = core.add_entity(at, "bc:trail_print", data):get_luaentity()
			check(restored.born == born and restored.blood and restored.direction
				and restored.object:get_properties().textures[1]:find("bc_track_blood.png", 1, true),
				"bloody print did not retain its age, direction and art")
		end
		local state, at = animal:get_staticdata(), deer:get_pos()
		deer:remove()
		deer = core.add_entity(at, "bc:deer", state)
		animal = deer:get_luaentity()
		check(animal.wounded and animal.arrows == 1 and animal.hunter == player:get_player_name(),
			"restored animal lost its wound, arrow or hunter")
	end) end)
	core.after(8.5, function() guarded("follow and butcher", function()
		if check(deer:get_pos() and animal.dead and animal.parts, "deer never went down after one arrow") then
			local down = deer:get_pos()
			local body = vector.add(down, vector.rotate({x = 0, y = 0.83, z = 0.25}, deer:get_rotation()))
			check(ray_hits(deer, vector.offset(body, 0, 2, 0), body), "carcass could not be pointed at over its body")
			local marks, distance, nearest = blood_near(here, 60), bc.hdist(here, down), 100
			for _, mark in ipairs(marks) do
				nearest = math.min(nearest, vector.distance(mark.object:get_pos(), down))
			end
			note("deer_trail", {blood_marks = #marks, metres = distance, last_mark_metres = nearest, down = down, start = here})
			check(distance > 5 and #marks >= 3 and nearest <= 3, "blood trail did not reach the carcass")
			check(st.p.obj.hunt, "delayed kill lost hunting credit")
			player:set_pos(vector.offset(down, 1, 0, 0))
			player:set_wielded_item(blade)
			st.butcher_at = nil
			animal:on_rightclick(player)
			check(inv:contains_item("main", "bc:arrow 6") and inv:contains_item("main", "bc:meat_raw"),
				"first cut did not return meat and the embedded arrow")
			st.butcher_at = nil
			animal:on_rightclick(player)
			check(not inv:contains_item("main", "bc:arrow 7"), "butchering duplicated an arrow")
			for _ = 1, #animal.parts do
				st.butcher_at = nil
				animal:on_rightclick(player)
			end
			local meat = inv:remove_item("main", "bc:meat_raw 99")
			check(meat:get_count() == 10, "deer did not yield ten portions of meat")
			local fire = vector.offset(floor, 1, 1, 0)
			core.set_node(fire, {name = "bc:campfire_unlit"})
			bc.ignite_fire(fire)
			local meta = core.get_meta(fire)
			local hearth = meta:get_inventory()
			hearth:set_stack("src", 1, meat)
			local cook_time = bc.cooking["bc:meat_raw"].time * meat:get_count()
			hearth:add_item("fuel", "bc:pine_trunk 3")
			-- Simulate the elapsed cooking time using the normal hearth timer.
			core.set_node(vector.offset(fire, 0, 2, 0), {name = "bc:stone"})
			meta:set_float("last", bc.clock - cook_time - 0.05)
			core.registered_nodes["bc:campfire"].on_timer(fire)
			local meals = hearth:remove_item("dst", "bc:meat_cooked 99")
			check(meals:get_count() == 10, "harvested venison could not all be cooked")
			st.v.kcal = 500
			bc.eat(meals, player)
			check(st.v.kcal == 1000 and meals:get_count() == 9, "eating harvested meat gave the wrong energy")
			note("deer_food", {portions = meat:get_count(), kcal_per_cooked_portion = st.v.kcal - 500})
		end
		player:set_pos(vector.offset(floor, 0, 0.5, 0))
		player:set_look_horizontal(0)
		player:set_look_vertical(0)
		local wall = vector.offset(floor, 0, 2, 5)
		core.set_node(wall, {name = "bc:stone"})
		player:set_wielded_item(ItemStack("bc:bow"))
		local spare = player:get_wielded_item()
		player:set_wielded_item(spare:get_definition().on_use(spare, player, {type = "nothing"}))
		core.after(0.8, function() guarded("missed arrow", function()
			local found = false
			for _, obj in ipairs(core.get_objects_inside_radius(wall, 3)) do
				local e = obj:get_luaentity()
				if e and e.name == "__builtin:item" and ItemStack(e.itemstring):get_name() == "bc:arrow" then found = true end
			end
			check(found, "missed arrow was not recoverable at the wall")
			hunt_grouse(player, floor, check, guarded, finish)
		end) end)
	end) end)
end
