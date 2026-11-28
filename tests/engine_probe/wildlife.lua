return function(player, check)
	local deer, rabbit, grouse, bear = bc.animals.deer, bc.animals.rabbit, bc.animals.grouse, bc.animals.bear
	local activity = bc.wildlife_activity
	check(activity(deer, 0.25, "Summer") > activity(deer, 0.5, "Summer")
		and activity(rabbit, 0.75, "Winter") > activity(rabbit, 0.5, "Winter"),
		"deer and rabbits did not become more active at dawn and dusk")
	check(activity(grouse, 0.5, "Winter") > activity(grouse, 0.05, "Winter")
		and activity(bear, 0.5, "Autumn") > activity(bear, 0.5, "Summer")
		and activity(bear, 0.5, "Winter") < 0.1, "daylight and seasonal wildlife activity lost")

	local saved = player:get_pos()
	local yaw, pitch = player:get_look_horizontal(), player:get_look_vertical()
	local wind, tod = bc.weather.wind, core.get_timeofday()
	bc.weather.wind = 0
	core.set_timeofday(0.5)
	-- An isolated strip above the landscape, with a canopy at the far end.
	local floor = vector.offset(vector.round(saved), 0, 88, 0)
	local function at(x, y) return vector.offset(floor, x, y, 0) end
	core.get_voxel_manip(at(-40, -2), at(60, 19))
	for x = 0, 30 do
		core.set_node(at(x, 0), {name = "bc:dirt_grass"})
		for y = 1, 3 do core.set_node(at(x, y), {name = "air"}) end
	end
	for y = 4, 17 do core.set_node(at(29, y), {name = y == 5 and "bc:oak_leaves" or "air"}) end
	player:set_pos(at(0, 0.5))
	player:set_look_vertical(0)

	-- Select one known habitat column every time while exercising the same
	-- terrain, sightline, species and grace checks as a natural spawn.
	local function populate(yaw_to_set, angle)
		player:set_look_horizontal(yaw_to_set)
		local random = math.random
		math.random = function(minimum)
			if angle then
				local first = angle
				angle = nil
				return first
			end
			return minimum or 0
		end
		local ok, err = pcall(bc.populate_wildlife, player, {player})
		math.random = random
		assert(ok, err)
		local animals = {}
		for _, ref in ipairs(core.get_objects_inside_radius(at(29, 0.6), 3)) do
			local entity = ref:get_luaentity()
			if entity and entity.def and bc.animals[entity.def.name] then animals[#animals + 1] = entity end
		end
		return animals
	end
	check(#populate(-math.pi / 2) == 0, "wildlife appeared in a visible clearing")
	local animals = populate(math.pi / 2)
	check(#animals == 1 and not animals[1].def.predator
		and math.abs(animals[1].object:get_pos().y - floor.y - 0.6) < 0.01,
		"no small-game or deer encounter on clear forest floor under canopy")
	local survivor = animals[1]
	if survivor then
		-- Six recent kills plus one live animal should fill the default
		-- local population, even after every carcass is gone.
		local clock, kill_site = bc.clock, at(-37, 0.5)
		for _, name in ipairs({"deer", "deer", "deer", "rabbit", "rabbit", "rabbit"}) do
			local ref = bc.spawn_animal(name, kill_site)
			ref:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 100}}, {x = 0, y = 0, z = 1})
			ref:remove()
		end
		local saved_hunts = core.deserialize(bc.storage:get_string("recent_hunts")) or {}
		local records = 0
		for _, hunt in ipairs(saved_hunts) do
			if vector.equals(hunt.pos, kill_site) then records = records + 1 end
		end
		check(records == 6 and #populate(math.pi / 2) == 1 and survivor.object:get_pos(),
			"local kills were forgotten on carcass removal or displaced a surviving animal")

		-- The same habitat column is available to a player outside the
		-- 75-node census around those kills.
		player:set_pos(at(58, 0.5))
		local across = populate(-math.pi / 2, 0.5)
		check(#across == 2, "a depleted hunting ground blocked a distant hunter")
		for _, a in ipairs(across) do if a ~= survivor then a.object:remove() end end
		player:set_pos(at(0, 0.5))
		bc.clock = clock + 4.1
		local early = populate(math.pi / 2)
		check(#early == 2, "small-game slots did not reopen after four hours")
		for _, a in ipairs(early) do
			if a ~= survivor then
				check(a.def.name ~= "deer", "deer recovered as quickly as small game")
				a.object:remove()
			end
		end
		bc.clock = clock + 12.1
		local late = populate(math.pi / 2)
		check(#late == 2 and late[1].def.name == survivor.def.name and late[2].def.name == survivor.def.name,
			"the habitat's original species did not return after recovery")
		for _, a in ipairs(late) do a.object:remove() end
		bc.clock = clock
	end

	local obj = bc.spawn_animal("deer", at(10, 0.5))
	local animal = obj:get_luaentity()
	local function think()
		animal.think = 0
		animal:on_step(0.45)
	end
	think()
	check(animal.state == "alert" and animal.speed == 0 and core.yaw_to_dir(animal.yaw).x < -0.99,
		"deer failed to stop and face an ordinary approach")
	core.set_node(at(5, 2), {name = "bc:oak_trunk"})
	think()
	check(animal.state == "idle" and animal.speed == 0, "deer did not settle after losing sight")
	core.remove_node(at(5, 2))
	think()
	animal.alert_until = core.get_us_time() - 1
	think()
	check(animal.state == "flee" and animal.speed == deer.run, "sustained exposure never flushed deer")
	animal.flee_until = core.get_us_time() - 1
	player:set_pos(at(7, 0.5))
	think()
	check(animal.state == "flee" and animal.flee_until > core.get_us_time(), "approaching closely did not spook deer")
	obj:remove()

	player:set_pos(saved)
	player:set_look_horizontal(yaw)
	player:set_look_vertical(pitch)
	bc.weather.wind = wind
	core.set_timeofday(tod)
end
