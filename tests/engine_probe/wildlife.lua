return function(player, check)
	local deer, rabbit, grouse, wolf, bear = bc.animals.deer, bc.animals.rabbit, bc.animals.grouse, bc.animals.wolf, bc.animals.bear
	local activity = bc.wildlife_activity
	check(activity(deer, 0.25, "Summer") > activity(deer, 0.5, "Summer")
		and activity(rabbit, 0.75, "Winter") > activity(rabbit, 0.5, "Winter"),
		"deer and rabbits did not become more active at dawn and dusk")
	check(activity(grouse, 0.5, "Winter") > activity(grouse, 0.05, "Winter")
		and activity(bear, 0.5, "Autumn") > activity(bear, 0.5, "Summer")
		and activity(bear, 0.5, "Winter") < 0.1, "daylight and seasonal wildlife activity lost")
	check(activity(deer, 0.5, "Autumn") > activity(deer, 0.5, "Summer")
		and activity(wolf, 0.5, "Winter") > activity(wolf, 0.5, "Summer")
		and activity(grouse, 0.5, "Spring") > activity(grouse, 0.5, "Summer"),
		"seasonal wildlife activity curve missing for deer, wolves or grouse")

	local saved = player:get_pos()
	local yaw, pitch = player:get_look_horizontal(), player:get_look_vertical()
	local wind, tod, clock0 = bc.weather.wind, core.get_timeofday(), bc.clock
	bc.weather.wind = 0
	core.set_timeofday(0.5)
	-- An isolated strip above the landscape, with a canopy at the far end.
	local floor = vector.offset(vector.round(saved), 0, 88, 0)
	local function at(x, y, z) return vector.offset(floor, x, y, z or 0) end
	core.get_voxel_manip(at(-40, -2, -6), at(60, 19, 44))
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
	local function think(entity)
		entity = entity or animal
		entity.think = 0
		entity:on_step(0.45)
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

	-- Seasonal habitat shifts: build a conifer grove beside an open grassy clearing,
	-- plus a player log cabin and an oak grove on a parallel elevated strip.
	local z0 = 30
	core.get_voxel_manip(at(-20, -2, z0 - 11), at(48, 19, z0 + 11))
	for x = -16, 44 do
		for z = z0 - 9, z0 + 9 do
			core.set_node(at(x, 0, z), {name = "bc:dirt_grass"})
			for y = 1, 11 do core.set_node(at(x, y, z), {name = "air"}) end
		end
	end
	for _, tx in ipairs({-12, -8, -5}) do
		for y = 1, 7 do core.set_node(at(tx, y, z0 - 2), {name = "bc:pine_tree"}) end
		for dx = -2, 2 do for dz = -2, 2 do
			for y = 4, 7 do
				if math.abs(dx) + math.abs(dz) <= 3 then
					core.set_node(at(tx + dx, y, z0 - 2 + dz), {name = "bc:pine_leaves"})
				end
			end
		end end
	end
	for x = 5, 13 do
		for z = z0 - 3, z0 + 3 do
			if (x + z) % 2 == 0 then core.set_node(at(x, 1, z), {name = "bc:grass_tuft"}) end
		end
	end
	-- A player-built log shelter must not count as natural forest cover.
	for x = 23, 27 do
		for z = z0 - 2, z0 + 2 do
			core.set_node(at(x, 3, z), {name = "bc:oak_trunk"})
		end
	end
	for y = 1, 4 do core.set_node(at(39, y, z0 - 2), {name = "bc:oak_tree"}) end
	for dx = -2, 2 do for dz = -2, 2 do
		for y = 4, 6 do core.set_node(at(39 + dx, y, z0 - 2 + dz), {name = "bc:oak_leaves"}) end
	end end

	local cover_spot = at(-8, 0.6, z0)
	local open_spot = at(9, 0.6, z0)
	local cabin_spot = at(25, 0.6, z0)
	local oak_spot = at(39, 0.6, z0)

	local h_cover = bc.wildlife_habitat(cover_spot)
	local h_open = bc.wildlife_habitat(open_spot)
	local h_cabin = bc.wildlife_habitat(cabin_spot)
	local h_oak = bc.wildlife_habitat(oak_spot)
	check(h_cover.cover >= 0.7 and h_cover.conifer >= 0.5, "conifer grove did not register as sheltered cover")
	check(h_open.cover == 0 and h_open.browse >= 0.7, "grassy clearing did not register as open browse")
	check(h_cabin.cover == 0, "player-built logs counted as wild forest cover")
	check(h_oak.cover >= 0.7 and h_oak.oak >= 0.5, "oak grove did not register oak canopy")

	local summer_open = bc.wildlife_spawn_weight(deer, open_spot, 0.5, "Summer")
	local summer_cover = bc.wildlife_spawn_weight(deer, cover_spot, 0.5, "Summer")
	local winter_open = bc.wildlife_spawn_weight(deer, open_spot, 0.5, "Winter")
	local winter_cover = bc.wildlife_spawn_weight(deer, cover_spot, 0.5, "Winter")
	check(summer_open > summer_cover * 2, "summer deer did not favor open feeding ground over woods")
	check(winter_cover > winter_open * 5 and winter_cover > summer_cover * 2,
		"winter deer did not shift into sheltered cover")
	check(winter_open > 0.05, "winter open ground zeroed out deer completely")
	check(bc.wildlife_habitat_weight(deer, h_oak, "Autumn") > bc.wildlife_habitat_weight(deer, h_oak, "Summer"),
		"autumn deer did not favor oak cover more than summer")
	local winter_prey = winter_open + bc.wildlife_spawn_weight(rabbit, open_spot, 0.5, "Winter")
		+ bc.wildlife_spawn_weight(grouse, open_spot, 0.5, "Winter")
	local winter_woods_prey = winter_cover + bc.wildlife_spawn_weight(rabbit, cover_spot, 0.5, "Winter")
		+ bc.wildlife_spawn_weight(grouse, cover_spot, 0.5, "Winter")
	check(winter_prey > 0.5 and winter_woods_prey > 2.0, "winter prey became unavailable")

	-- Winter yarding: deer under sheltered cover spawn in small groups of 2-3.
	local st = bc.state(player)
	local saved_born = st.p.born
	local summer_clock = 12
	local winter_clock = math.floor(bc.year_len * 0.625) * 24 + 12
	check(bc.sim.season(summer_clock / 24, bc.year_len) == "Summer"
		and bc.sim.season(winter_clock / 24, bc.year_len) == "Winter", "test season clocks mismatched")
	bc.clock = winter_clock
	st.p.born = winter_clock -- keep predator grace active so the deterministic roll selects deer
	player:set_pos(at(22, 0.5, z0))
	player:set_look_horizontal(-math.pi / 2) -- facing east; pine cover at x=-7 is 29 nodes behind
	local yard_random = math.random
	local first_call = true
	math.random = function(minimum)
		if first_call then
			first_call = false
			return 0.5 -- angle = pi (west toward pine cover)
		end
		return minimum or 0
	end
	local ok, err = pcall(bc.populate_wildlife, player, {player})
	math.random = yard_random
	st.p.born = saved_born
	assert(ok, err)
	local yard = {}
	for _, ref in ipairs(core.get_objects_inside_radius(cover_spot, 6)) do
		local e = ref:get_luaentity()
		if e and e.def and e.def.name == "deer" then yard[#yard + 1] = ref end
	end
	check(#yard >= 2, "winter deer under sheltered cover did not yard in a small group")
	for _, ref in ipairs(yard) do ref:remove() end

	-- Seasonal wandering: on the forest edge, deer steer into browse in summer and cover in winter.
	player:set_pos(at(58, 0.5, 0)) -- beyond def.sight * 2.5 from (0, 0.5, z0)
	local border = at(0, 0.5, z0)
	local function sample_wander(clock_val)
		bc.clock = clock_val
		local ref = bc.spawn_animal("deer", border)
		local ent = ref:get_luaentity()
		local to_open, to_cover = 0, 0
		for _ = 1, 60 do
			ref:set_pos(border)
			ent.state, ent.speed, ent.timer = "idle", 0, 0
			think(ent)
			local dir = core.yaw_to_dir(ent.yaw)
			if dir.x > 0.2 then to_open = to_open + 1
			elseif dir.x < -0.2 then to_cover = to_cover + 1 end
		end
		ref:remove()
		return to_open, to_cover
	end
	local sum_open, sum_cover = sample_wander(summer_clock)
	local win_open, win_cover = sample_wander(winter_clock)
	check(sum_open > sum_cover and win_cover > win_open * 2,
		string.format("deer wandering did not shift with seasons (summer %d/%d, winter %d/%d)",
			sum_open, sum_cover, win_cover, win_open))

	-- Discoverability: winter deer tracks & sightings under cover, and winter wolf boldness.
	local saved_notes = table.copy(st.p.notes)
	local saved_cond, saved_scent, saved_fire = st.v.condition, st.scent, st.clim.near_fire
	local saved_wield = player:get_wielded_item()
	st.p.notes.winter_deer = nil
	st.p.notes.winter_wolves = nil
	st.p.notes.fire_wolves = nil

	bc.clock = summer_clock
	local dref = bc.spawn_animal("deer", cover_spot)
	local dent = dref:get_luaentity()
	bc.leave_print(dent, vector.offset(cover_spot, -2, 0, 0), cover_spot)
	local sprint_summer = dent.prints and dent.prints[#dent.prints]
	if check(sprint_summer, "deer left no print in cover for seasonal check") then
		sprint_summer:get_luaentity():on_rightclick(player)
		check(not st.p.notes.winter_deer, "summer deer tracks unlocked winter cover discovery")
		sprint_summer:remove()
	end
	bc.clock = winter_clock
	dent.last_print = nil
	bc.leave_print(dent, vector.offset(cover_spot, -2, 0, 0), cover_spot)
	local sprint_winter = dent.prints and dent.prints[#dent.prints]
	if check(sprint_winter, "winter deer left no print in cover") then
		sprint_winter:get_luaentity():on_rightclick(player)
		check(st.p.notes.winter_deer, "inspecting winter deer tracks in cover did not unlock journal discovery")
		sprint_winter:remove()
	end
	st.p.notes.winter_deer = nil
	player:set_pos(at(-1, 0.5, z0))
	player:set_look_horizontal(math.pi / 2)
	dref:set_pos(cover_spot)
	think(dent)
	check(st.p.notes.winter_deer, "sighting a deer under winter cover did not unlock journal discovery")
	dref:remove()

	st.v.condition, st.scent, st.clim.near_fire = 100, nil, false
	player:set_wielded_item(ItemStack(""))
	player:set_pos(at(0, 0.5, z0))
	local wref = bc.spawn_animal("wolf", at(9, 0.5, z0))
	local went = wref:get_luaentity()
	bc.clock = summer_clock
	think(went)
	check(went.state == "wary" and not st.p.notes.winter_wolves,
		"wolf attacked a healthy player at 9m in summer daylight")
	bc.clock = winter_clock
	wref:set_pos(at(9, 0.5, z0))
	think(went)
	check(went.state == "chase" and st.p.notes.winter_wolves,
		"winter wolf did not grow bolder in daylight or unlock discovery")
	player:set_wielded_item(ItemStack("bc:torch"))
	wref:set_pos(at(9, 0.5, z0))
	think(went)
	check(went.state == "wary" and st.p.notes.fire_wolves,
		"torch did not deter a bold winter wolf")
	wref:remove()

	-- Moose and American bison: distinct habitats, defensive behavior, herd reaction, sign and yields.
	local moose, bison = bc.animals.moose, bc.animals.bison
	check(moose and bison, "moose or bison not registered")
	check(moose.biomes.taiga and moose.biomes.forest and not moose.biomes.grassland,
		"moose biomes should be wet/wooded northern country")
	check(bison.biomes.grassland and bison.biomes.scrubland and not bison.biomes.forest and not bison.biomes.taiga,
		"bison biomes should be open plains and scrub")
	for wx = -14, -11 do
		for wz = z0 + 3, z0 + 5 do
			core.set_node(at(wx, 0, wz), {name = "bc:river_water_source"})
		end
	end
	core.set_node(at(-10, 1, z0 + 3), {name = "bc:cattail"})
	local h_wet = bc.wildlife_habitat(cover_spot)
	local h_dry = bc.wildlife_habitat(open_spot)
	check(h_wet.water > 0.7 and h_dry.water == 0, "wet riverbank did not register water habitat")
	check(bc.wildlife_habitat_weight(moose, h_wet, "Summer") > bc.wildlife_habitat_weight(moose, h_dry, "Summer") * 4,
		"summer moose did not favor wet wooded habitat")
	check(bc.wildlife_habitat_weight(bison, h_dry, "Summer") > bc.wildlife_habitat_weight(bison, h_wet, "Summer") * 4
		and bc.wildlife_habitat_weight(bison, h_dry, "Winter") > bc.wildlife_habitat_weight(bison, h_wet, "Winter") * 2,
		"bison did not favor open browse year-round")

	local autumn_clock = math.floor(bc.year_len * 0.35) * 24 + 12
	check(bc.sim.season(autumn_clock / 24, bc.year_len) == "Autumn", "autumn test clock mismatched")
	st.p.notes.moose_space, st.p.notes.bison_herd = nil, nil
	st.p.notes.track_moose, st.p.notes.track_bison = nil, nil
	st.clim.near_fire = false
	player:set_wielded_item(ItemStack(""))

	-- Moose and bison hit areas turn with their long bodies.
	local function ray_hits(ref, from, to)
		for pt in core.raycast(from, to, true, false) do
			if pt.type == "object" and pt.ref == ref then return true end
		end
		return false
	end
	local mhit_pos = at(10, 0.5, z0)
	local mref = bc.spawn_animal("moose", mhit_pos)
	local ment = mref:get_luaentity()
	ment.yaw, ment.think = 0, 1
	ment:on_step(0)
	check(ray_hits(mref, vector.offset(mhit_pos, -2, 1.4, 1.0), vector.offset(mhit_pos, 2, 1.4, 1.0)),
		"front of visible moose is outside its hit area")
	ment.yaw, ment.think = math.pi / 2, 1
	ment:on_step(0)
	check(ray_hits(mref, vector.offset(mhit_pos, -1.0, 1.4, -2), vector.offset(mhit_pos, -1.0, 1.4, 2))
		and not ray_hits(mref, vector.offset(mhit_pos, 0, 1.2, 0.9), vector.offset(mhit_pos, 0, 1.2, 2)),
		"moose hit area did not turn cleanly with its body")

	-- Moose: stands ground and warns at 10m in summer, charges at 10m in autumn rut,
	-- ignores handheld torch when crowded, disengages once clear, and breaks at low HP.
	bc.clock = summer_clock
	player:set_pos(at(0, 0.5, z0))
	mref:set_pos(mhit_pos)
	think(ment)
	check(ment.state == "alert" and ment.speed == 0, "moose did not stand its ground and warn at 10m in summer")
	bc.clock = autumn_clock
	mref:set_pos(mhit_pos)
	think(ment)
	check(ment.state == "chase" and st.p.notes.moose_space,
		"moose did not grow more aggressive in autumn rut or record discovery")
	player:set_pos(at(-10, 0.5, z0))
	mref:set_pos(mhit_pos)
	think(ment)
	check(ment.state == "idle" and not ment.provoked, "uninjured moose did not disengage once hunter cleared range")
	bc.clock = summer_clock
	player:set_wielded_item(ItemStack("bc:torch"))
	player:set_pos(at(3, 0.5, z0))
	mref:set_pos(mhit_pos)
	think(ment)
	check(ment.state == "alert", "unprovoked moose gave no warning beat on first sight")
	think(ment)
	check(ment.state == "chase", "handheld torch deterred a crowded moose")
	st.clim.near_fire = true
	think(ment)
	check(ment.state == "alert", "burning campfire did not hold back an unprovoked moose")
	st.clim.near_fire = false
	player:set_wielded_item(ItemStack(""))
	player:set_pos(at(0, 0.5, z0))
	mref:set_pos(at(12, 0.5, z0))
	ment.hp, ment.state, ment.provoked = moose.hp, "idle", nil
	mref:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 10}}, {x = 1, y = 0, z = 0})
	check(ment.provoked, "wounded healthy moose did not turn defensive")
	mref:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 32}}, {x = 1, y = 0, z = 0})
	check(ment.state == "flee", "badly wounded moose never broke and fled")
	mref:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 100}}, {x = 1, y = 0, z = 0})
	local m_meat, m_hide, m_antler = 0, 0, 0
	for _, p in ipairs(ment.parts or {}) do
		if p == "bc:meat_raw" then m_meat = m_meat + 1
		elseif p == "bc:hide_raw" then m_hide = m_hide + 1
		elseif p == "bc:antler" then m_antler = m_antler + 1 end
	end
	check(ment.dead and m_meat == 18 and m_hide == 5 and m_antler == 2, "moose carcass yield mismatch")
	mref:remove()

	-- Bison: holds calmly at 11m, stampedes as a herd from a distant shot (>15m),
	-- counter-charges with nearby herd mates from a close hit (<=15m), and yields rich carcass.
	bc.clock = summer_clock
	player:set_pos(at(0, 0.5, z0))
	local bhit_pos = at(11, 0.5, z0)
	local b1 = bc.spawn_animal("bison", bhit_pos)
	local b2 = bc.spawn_animal("bison", at(14, 0.5, z0))
	local be1, be2 = b1:get_luaentity(), b2:get_luaentity()
	be1.yaw, be1.think = math.pi / 2, 1
	be1:on_step(0)
	check(ray_hits(b1, vector.offset(bhit_pos, -0.9, 1.0, -2), vector.offset(bhit_pos, -0.9, 1.0, 2))
		and not ray_hits(b1, vector.offset(bhit_pos, 0, 1.0, 0.9), vector.offset(bhit_pos, 0, 1.0, 2)),
		"bison hit area did not turn cleanly with its body")
	think(be1)
	check(be1.state == "alert" and be1.speed == 0, "bison did not hold ground calmly at 11m")
	player:set_pos(at(-3, 0.5, z0)) -- 17m from b1 (> charge_hit_range 15)
	b1:set_pos(at(14, 0.5, z0))
	b2:set_pos(at(17, 0.5, z0))
	b1:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 9}}, {x = 1, y = 0, z = 0})
	check(be1.state == "flee" and be2.state == "flee" and st.p.notes.bison_herd,
		"distant shot on bison did not trigger a herd stampede or discovery")
	be1.hp, be1.state, be1.provoked, be1.flee_until = bison.hp, "idle", nil, nil
	be2.hp, be2.state, be2.provoked, be2.flee_until = bison.hp, "idle", nil, nil
	player:set_pos(at(0, 0.5, z0)) -- 10m from b1, 13m from b2
	b1:set_pos(at(10, 0.5, z0))
	b2:set_pos(at(13, 0.5, z0))
	b1:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 9}}, {x = 1, y = 0, z = 0})
	check(be1.provoked and be2.provoked, "close hit on bison did not provoke defensive herd rally")
	think(be1)
	check(be1.state == "chase", "provoked close bison did not charge")
	b1:punch(player, 1, {full_punch_interval = 1, damage_groups = {fleshy = 100}}, {x = 1, y = 0, z = 0})
	local b_meat, b_hide, b_fat = 0, 0, 0
	for _, p in ipairs(be1.parts or {}) do
		if p == "bc:meat_raw" then b_meat = b_meat + 1
		elseif p == "bc:hide_raw" then b_hide = b_hide + 1
		elseif p == "bc:fat" then b_fat = b_fat + 1 end
	end
	check(be1.dead and b_meat == 20 and b_hide == 6 and b_fat == 6, "bison carcass yield mismatch")
	b1:remove()
	b2:remove()

	-- Recognizable tracks and long-range audible sign for moose and bison.
	local sm = bc.spawn_animal("moose", at(5, 0.5, z0))
	local sme = sm:get_luaentity()
	sme.state = "chase"
	bc.leave_print(sme, at(3, 0.5, z0), at(5, 0.5, z0))
	local mprint = sme.prints and sme.prints[#sme.prints]
	if check(mprint, "moving moose left no track") then
		mprint:get_luaentity():on_rightclick(player)
		check(st.p.notes.track_moose, "inspecting moose tracks did not record journal note")
		mprint:remove()
	end
	local mcall = bc.hunt.game_sound(at(41, 0.5, z0), false)
	check(mcall and mcall.text == "Heavy crashing steps", "moving moose was not audible at 36m")
	sm:remove()

	local sb = bc.spawn_animal("bison", at(5, 0.5, z0))
	local sbe = sb:get_luaentity()
	sbe.state = "chase"
	bc.leave_print(sbe, at(3, 0.5, z0), at(5, 0.5, z0))
	local bprint = sbe.prints and sbe.prints[#sbe.prints]
	if check(bprint, "moving bison left no track") then
		bprint:get_luaentity():on_rightclick(player)
		check(st.p.notes.track_bison, "inspecting bison tracks did not record journal note")
		bprint:remove()
	end
	local bcall = bc.hunt.game_sound(at(43, 0.5, z0), false)
	check(bcall and bcall.text == "Heavy hooves", "moving bison was not audible at 38m")
	sb:remove()

	for x = -16, 18 do
		for z = z0 - 9, z0 + 9 do
			for y = 0, 8 do core.remove_node(at(x, y, z)) end
		end
	end
	st.p.notes = saved_notes
	st.v.condition, st.scent, st.clim.near_fire = saved_cond, saved_scent, saved_fire
	player:set_wielded_item(saved_wield)
	player:set_pos(saved)
	player:set_look_horizontal(yaw)
	player:set_look_vertical(pitch)
	bc.weather.wind = wind
	bc.clock = clock0
	core.set_timeofday(tod)
end
