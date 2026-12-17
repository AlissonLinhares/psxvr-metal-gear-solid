using System;
using System.Linq;

namespace ReIntegral
{
    /*
     * Entries of the "Start Level" list. Names follow the stage names recorded for the map editor
     * (renderers/godot/project/addons/mgs_editor/stage_names.json, from the pinned mgs_reversing
     * README); stages that share a name there get the moment of the story or a part number.
     * Disc is the campaign disc the stage is played from: voices and cutscenes differ per disc.
     */
    public sealed class StageEntry
    {
        public readonly string Id, Name;
        public readonly int Disc;

        public StageEntry(string id, string name, int disc = 1)
        {
            Id = id;
            Name = name;
            Disc = disc;
        }

        public override string ToString() { return Name; }
    }

    public static class StageList
    {
        public const string Normal = "title";

        public static readonly StageEntry[] Entries = {
            new StageEntry(Normal, "Normal start (title screen)"),

            new StageEntry("s00a", "Cargo Dock"),
            new StageEntry("s01a", "Heliport"),
            new StageEntry("s02a", "Tank Hangar"),
            new StageEntry("s02b", "Tank Hangar (variant 2)"),
            new StageEntry("s02c", "Tank Hangar (before contacting Meryl)"),
            new StageEntry("s02d", "Tank Hangar (after contacting Meryl)"),
            new StageEntry("s02e", "Tank Hangar (after the torture)"),
            new StageEntry("s03a", "Holding Cells"),
            new StageEntry("s03d", "Holding Cells (variant 2)"),
            new StageEntry("s03e", "Holding Cells (ambush by soldiers)"),
            new StageEntry("s04a", "Armory"),
            new StageEntry("s04b", "Armory South (Revolver Ocelot fight)"),
            new StageEntry("s04c", "Armory South"),
            new StageEntry("s05a", "Canyon"),
            new StageEntry("s06a", "Nuclear Warhead Storage Building 1F"),
            new StageEntry("s07a", "Nuclear Warhead Storage Building B1"),
            new StageEntry("s07c", "Nuclear Warhead Storage Building B1 (variant 2)"),
            new StageEntry("s07b", "Commander's Room"),
            new StageEntry("s08a", "Nuclear Warhead Storage Building B2"),
            new StageEntry("s08c", "Corridor to the Laboratory"),
            new StageEntry("s08b", "Laboratory"),
            new StageEntry("s09a", "Caves"),
            new StageEntry("s10a", "Underground Passage"),
            new StageEntry("s03b", "Medical Room"),
            new StageEntry("s03c", "Medical Room (variant 2)"),
            new StageEntry("s11a", "Communication Tower A"),
            new StageEntry("s11b", "Communication Tower A Roof"),
            new StageEntry("s11d", "Communication Tower A Wall (rappel)"),
            new StageEntry("s11i", "Communication Tower Walkway"),
            new StageEntry("s11c", "Communication Tower B"),
            new StageEntry("s11g", "Communication Tower B Roof"),
            new StageEntry("s11h", "Communication Tower B Roof (Hind D fight)"),
            new StageEntry("s11e", "Communication Tower B Elevator"),
            new StageEntry("s12a", "Snowfield"),
            new StageEntry("s12b", "Snowfield (after Sniper Wolf)"),
            new StageEntry("s12c", "Snowfield (after Sniper Wolf, variant 2)"),
            new StageEntry("s13a", "Blast Furnace", 2),
            new StageEntry("s14e", "Cargo Elevator", 2),
            new StageEntry("s15a", "Warehouse", 2),
            new StageEntry("s15c", "Warehouse (variant 2)", 2),
            new StageEntry("s15b", "Warehouse North", 2),
            new StageEntry("s16a", "Underground Base 1F", 2),
            new StageEntry("s16b", "Underground Base 2F", 2),
            new StageEntry("s16c", "Underground Base 3F", 2),
            new StageEntry("s16d", "Underground Base Control Room", 2),
            new StageEntry("s17a", "Supply Route (Metal Gear REX fight)", 2),
            new StageEntry("s18a", "Supply Route (Liquid Snake fight)", 2),
            new StageEntry("s19a", "Escape Route (garage)", 2),
            new StageEntry("s19b", "Escape Route (tunnel)", 2),

            new StageEntry("s03ar", "RED version: Holding Cells"),
            new StageEntry("s03dr", "RED version: Holding Cells (variant 2)"),
            new StageEntry("s03er", "RED version: Holding Cells (ambush by soldiers)"),
            new StageEntry("s04br", "RED version: Armory South (Revolver Ocelot fight)"),
            new StageEntry("s07cr", "RED version: Nuclear Warhead Storage Building B1"),
            new StageEntry("s07br", "RED version: Commander's Room"),
            new StageEntry("s08cr", "RED version: Corridor to the Laboratory"),
            new StageEntry("s08br", "RED version: Laboratory"),
            new StageEntry("s09ar", "RED version: Caves"),
            new StageEntry("s10ar", "RED version: Underground Passage"),
            new StageEntry("s17ar", "RED version: Supply Route (Metal Gear REX fight)", 2),
            new StageEntry("s18ar", "RED version: Supply Route (Liquid Snake fight)", 2),
            new StageEntry("s19ar", "RED version: Escape Route (garage)", 2),
            new StageEntry("s19br", "RED version: Escape Route (tunnel)", 2),

            new StageEntry("opening", "Cutscene: Opening movie"),
            new StageEntry("d00a", "Cutscene: Cargo Dock"),
            new StageEntry("d01a", "Cutscene: Heliport"),
            new StageEntry("d03a", "Cutscene: Holding Cells"),
            new StageEntry("d11c", "Cutscene: Communication Tower B"),
            new StageEntry("d16e", "Cutscene: Underground Base", 2),
            new StageEntry("d18a", "Cutscene: Supply Route", 2),
            new StageEntry("d18ar", "Cutscene: Supply Route (RED version)", 2),
            new StageEntry("ending", "Cutscene: Ending", 2),
            new StageEntry("endingr", "Cutscene: Ending (RED version)", 2),
            new StageEntry("s20a", "Cutscene: Ending (variant 2)", 2),
            new StageEntry("s20ar", "Cutscene: Ending (variant 2, RED version)", 2),
            new StageEntry("roll", "Cutscene: Staff roll", 2),

            new StageEntry("abst", "Menu: Save / Load"),
            new StageEntry("option", "Menu: Options"),
            new StageEntry("preope", "Menu: Previous Operations"),
            new StageEntry("brf", "Menu: Briefing"),
            new StageEntry("camera", "Menu: Photo album"),
            new StageEntry("demosel", "Menu: Demo Theater"),
            new StageEntry("rank", "Menu: Ranking"),
            new StageEntry("change", "Menu: Disc change"),

            new StageEntry("select", "Debug: Main menu"),
            new StageEntry("select1", "Debug: Stage select (Cargo Dock to Armory)"),
            new StageEntry("select2", "Debug: Stage select (Canyon to Caves)"),
            new StageEntry("select3", "Debug: Stage select (Underground Passage to Cargo Elevator)"),
            new StageEntry("select4", "Debug: Stage select (Warehouse to Ending)", 2),
            new StageEntry("selectd", "Debug: Cutscene select"),
            new StageEntry("sound", "Debug: Sound test")
        };

        /* The entry of a saved stage id; an unknown one (an old settings file) means the normal start. */
        public static StageEntry Find(string id)
        {
            return Entries.FirstOrDefault(entry => String.Equals(entry.Id, id, StringComparison.Ordinal)) ?? Entries[0];
        }
    }
}
