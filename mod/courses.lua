-- The rally side: the courses, the rallies and the championship.
--
-- A course is a name and a file, stage-<id>.lua beside this one. The courses are the ground GTA VI's own off-road
-- races are run on: the eight Animal Crackers races, by the four groups the game puts them in. All eight come with
-- the mod, their lines read from the game's own track files (each file's head says how). A course without a file
-- shows as "not recorded yet" until you drive it once with the recorder (the menu's "Record your own stage"), and
-- the rallies run with the courses that have one.
--
-- The mod follows the ground the game's races use and leaves the races themselves alone. To add a spot of your
-- own, add a line to an area (the id: small letters, digits and dashes, 24 at most), or record into one of the
-- menu's free slots.
return {
  areas = {
    {
      id = "bigpine", name = "Animal Crackers: Big Pine",
      courses = {
        {id = "ac-wetlands-circuit", name = "Wetlands Circuit"},
        {id = "ac-landfill", name = "Landfill"},
      },
    },
    {
      id = "grayson", name = "Animal Crackers: Grayson",
      courses = {
        {id = "ac-red-canyon-run", name = "Red Canyon Run"},
        {id = "ac-farm-tour", name = "Farm Tour"},
      },
    },
    {
      id = "ranchers", name = "Animal Crackers: Ranchers",
      courses = {
        {id = "ac-golf-tour", name = "Golf Tour"},
        {id = "ac-log-jam", name = "Log Jam"},
      },
    },
    {
      id = "redshaws", name = "Animal Crackers: Redshaw's",
      courses = {
        {id = "ac-strip-mine", name = "Strip Mine"},
        {id = "ac-mountainside", name = "Mountainside"},
      },
    },
  },

  -- How many free slots the menu offers for spots of your own (stage-custom-1.lua and so on).
  custom_slots = 8,

  -- A rally is a list of stages in the order they are run. reverse = true runs a course from its other end;
  -- service = true puts a service (the car is repaired) before that stage. The last stage is the power stage.
  -- A rally none of whose stages has a file is not shown.
  rallies = {
    {
      id = "crackers", name = "Animal Crackers Rally",
      stages = {
        {course = "ac-wetlands-circuit"},
        {course = "ac-landfill"},
        {course = "ac-red-canyon-run"},
        {course = "ac-farm-tour", service = true},
        {course = "ac-golf-tour"},
        {course = "ac-log-jam"},
      },
    },
    {
      id = "backroads", name = "Backroads Reverse Rally",
      stages = {
        {course = "ac-red-canyon-run", reverse = true},
        {course = "ac-wetlands-circuit", reverse = true},
        {course = "ac-strip-mine"},
        {course = "ac-golf-tour", reverse = true, service = true},
        {course = "ac-landfill", reverse = true},
        {course = "ac-farm-tour", reverse = true},
      },
    },
    {
      id = "redshaws", name = "Redshaw's Hill Rally",
      stages = {
        {course = "ac-strip-mine"},
        {course = "ac-mountainside"},
        {course = "ac-mountainside", reverse = true, service = true},
        {course = "ac-strip-mine", reverse = true},
      },
    },
    {
      id = "leonida", name = "Leonida Dirt Finale",
      stages = {
        {course = "ac-mountainside", reverse = true},
        {course = "ac-landfill"},
        {course = "ac-golf-tour"},
        {course = "ac-farm-tour", service = true},
        {course = "ac-wetlands-circuit", reverse = true},
        {course = "ac-log-jam", reverse = true},
      },
    },
  },

  -- The championship: its rounds are rallies from the list above, by id. A rally made of your own spots
  -- ("custom", there once two free slots are recorded) joins as the last round.
  championship = {
    name = "Leonida Dirt Championship",
    rounds = {"crackers", "backroads", "redshaws", "leonida"},
  },
}
