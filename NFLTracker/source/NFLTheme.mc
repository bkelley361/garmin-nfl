import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.Lang;

(:background, :glance)
class NFLTheme {

    public static const ALL_TEAMS = [
        "ARI", "ATL", "BAL", "BUF", "CAR", "CHI", "CIN", "CLE",
        "DAL", "DEN", "DET", "GB",  "HOU", "IND", "JAX", "KC",
        "LV",  "LAC", "LAR", "MIA", "MIN", "NE",  "NO",  "NYG",
        "NYJ", "PHI", "PIT", "SF",  "SEA", "TB",  "TEN", "WAS"
    ] as Array<String>;

    // Team nickname / mascot
    public static function getTeamName(team as String?) as String {
        if (team == null) { return ""; }
        if (team.equals("ARI")) { return "Cardinals"; }
        if (team.equals("ATL")) { return "Falcons"; }
        if (team.equals("BAL")) { return "Ravens"; }
        if (team.equals("BUF")) { return "Bills"; }
        if (team.equals("CAR")) { return "Panthers"; }
        if (team.equals("CHI")) { return "Bears"; }
        if (team.equals("CIN")) { return "Bengals"; }
        if (team.equals("CLE")) { return "Browns"; }
        if (team.equals("DAL")) { return "Cowboys"; }
        if (team.equals("DEN")) { return "Broncos"; }
        if (team.equals("DET")) { return "Lions"; }
        if (team.equals("GB"))  { return "Packers"; }
        if (team.equals("HOU")) { return "Texans"; }
        if (team.equals("IND")) { return "Colts"; }
        if (team.equals("JAX")) { return "Jaguars"; }
        if (team.equals("KC"))  { return "Chiefs"; }
        if (team.equals("LV"))  { return "Raiders"; }
        if (team.equals("LAC")) { return "Chargers"; }
        if (team.equals("LAR")) { return "Rams"; }
        if (team.equals("MIA")) { return "Dolphins"; }
        if (team.equals("MIN")) { return "Vikings"; }
        if (team.equals("NE"))  { return "Patriots"; }
        if (team.equals("NO"))  { return "Saints"; }
        if (team.equals("NYG")) { return "Giants"; }
        if (team.equals("NYJ")) { return "Jets"; }
        if (team.equals("PHI")) { return "Eagles"; }
        if (team.equals("PIT")) { return "Steelers"; }
        if (team.equals("SF"))  { return "49ers"; }
        if (team.equals("SEA")) { return "Seahawks"; }
        if (team.equals("TB"))  { return "Buccaneers"; }
        if (team.equals("TEN")) { return "Titans"; }
        if (team.equals("WAS")) { return "Commanders"; }
        return team;
    }

    // Convert team abbreviation to 1-based index (0 = NONE)
    public static function getTeamIndex(team as String?) as Number {
        if (team == null || team.equals("NONE") || team.length() == 0) {
            return 0;
        }
        for (var i = 0; i < ALL_TEAMS.size(); i++) {
            if (ALL_TEAMS[i].equals(team)) {
                return i + 1;
            }
        }
        return 0;
    }

    // Convert 1-based index to team code (0 = NONE)
    public static function getTeamByIndex(index as Number?) as String {
        if (index == null || index <= 0 || index > ALL_TEAMS.size()) {
            return "NONE";
        }
        return ALL_TEAMS[index - 1];
    }

    // Retrieve active favorite team code (e.g., "KC", or "NONE")
    public static function getFavoriteTeam() as String {
        // First check Application.Storage
        var stored = Storage.getValue("favoriteTeam");
        if (stored != null) {
            if (stored instanceof String) {
                var s = stored as String;
                if (s.length() > 0 && !s.equals("NONE")) {
                    return s;
                }
            } else if (stored instanceof Number) {
                var num = stored as Number;
                if (num > 0) {
                    return getTeamByIndex(num);
                }
            }
        }

        // Fallback to Application.Properties (from Garmin Connect Mobile settings)
        if (Application has :Properties && Properties has :getValue) {
            try {
                var propVal = Properties.getValue("favoriteTeam");
                if (propVal instanceof Number) {
                    var n = propVal as Number;
                    if (n > 0) {
                        var code = getTeamByIndex(n);
                        Storage.setValue("favoriteTeam", code);
                        return code;
                    }
                } else if (propVal instanceof String) {
                    var str = propVal as String;
                    if (str.length() > 0 && !str.equals("NONE")) {
                        Storage.setValue("favoriteTeam", str);
                        return str;
                    }
                }
            } catch (e) {
            }
        }

        return "NONE";
    }

    // Persist new favorite team selection across Storage & Properties
    public static function setFavoriteTeam(teamCode as String) as Void {
        Storage.setValue("favoriteTeam", teamCode);
        if (Application has :Properties && Properties has :setValue) {
            try {
                Properties.setValue("favoriteTeam", getTeamIndex(teamCode));
            } catch (e) {
            }
        }
    }

    // Notification alert mode: 0=FAV_ONLY, 1=SMART_DIGEST, 2=SCORES_ONLY, 3=ALL_EVENTS
    public static function getAlertMode() as Number {
        var mode = Storage.getValue("alertMode");
        if (mode instanceof Number) {
            return mode as Number;
        }
        if (Application has :Properties && Properties has :getValue) {
            try {
                var p = Properties.getValue("alertMode");
                if (p instanceof Number) {
                    return p as Number;
                }
            } catch (e) {
            }
        }
        return 1; // Default to Smart Summary
    }

    public static function setAlertMode(mode as Number) as Void {
        Storage.setValue("alertMode", mode);
        if (Application has :Properties && Properties has :setValue) {
            try {
                Properties.setValue("alertMode", mode);
            } catch (e) {
            }
        }
    }

    public static function getAlertModeName(mode as Number) as String {
        if (mode == 0) { return "Fav Team Only"; }
        if (mode == 1) { return "Smart Summary"; }
        if (mode == 2) { return "Scores Only"; }
        if (mode == 3) { return "All Events"; }
        return "Smart Summary";
    }

    // Checks if a given game dictionary involves the favorite team
    public static function isFavoriteGame(g as Dictionary?, favTeam as String?) as Boolean {
        if (g == null || favTeam == null || favTeam.equals("NONE") || favTeam.length() == 0) {
            return false;
        }
        var away = g["away"];
        var home = g["home"];
        return (away != null && away.equals(favTeam)) || (home != null && home.equals(favTeam));
    }

    // Sorts the NFL game slate so the favorite team is ALWAYS prioritized at index 0.
    // If no favorite team is set, sorts live games first, then scheduled, then completed.
    public static function sortGamesWithFavorite(games as Array<Dictionary>?, favTeam as String?) as Array<Dictionary> {
        if (games == null || games.size() <= 1) {
            return (games != null) ? games : [] as Array<Dictionary>;
        }

        if (favTeam == null) {
            favTeam = getFavoriteTeam();
        }

        var favGame = null as Dictionary?;
        var liveGames = [] as Array<Dictionary>;
        var preGames = [] as Array<Dictionary>;
        var postGames = [] as Array<Dictionary>;

        for (var i = 0; i < games.size(); i++) {
            var g = games[i];
            if (g == null || !(g instanceof Dictionary)) {
                continue;
            }

            if (favGame == null && isFavoriteGame(g, favTeam)) {
                favGame = g;
            } else {
                var state = g["state"];
                if (state != null && state.equals("in")) {
                    liveGames.add(g);
                } else if (state != null && state.equals("pre")) {
                    preGames.add(g);
                } else {
                    postGames.add(g);
                }
            }
        }

        var result = [] as Array<Dictionary>;

        // 1. Favorite team game takes PRIORITY #1 if set
        if (favGame != null) {
            result.add(favGame);
        }

        // 2. Next: any live games currently in progress
        for (var l = 0; l < liveGames.size(); l++) {
            result.add(liveGames[l]);
        }

        // 3. Next: scheduled upcoming games
        for (var p = 0; p < preGames.size(); p++) {
            result.add(preGames[p]);
        }

        // 4. Finally: completed games
        for (var f = 0; f < postGames.size(); f++) {
            result.add(postGames[f]);
        }

        return result;
    }

    // Primary team brand color
    public static function getTeamColor(team as String?) as Number {
        if (team == null) { return 0x334155; }
        if (team.equals("ARI")) { return 0x97233F; } // Cardinals Cardinal Red
        if (team.equals("ATL")) { return 0xA71930; } // Falcons Red
        if (team.equals("BAL")) { return 0x241773; } // Ravens Purple
        if (team.equals("BUF")) { return 0x00338D; } // Bills Royal Blue
        if (team.equals("CAR")) { return 0x0085CA; } // Panthers Blue
        if (team.equals("CHI")) { return 0xC83803; } // Bears Orange
        if (team.equals("CIN")) { return 0xFB4F14; } // Bengals Orange
        if (team.equals("CLE")) { return 0x311D00; } // Browns Brown
        if (team.equals("DAL")) { return 0x003594; } // Cowboys Blue
        if (team.equals("DEN")) { return 0xFB4F14; } // Broncos Orange
        if (team.equals("DET")) { return 0x0076B6; } // Lions Honolulu Blue
        if (team.equals("GB"))  { return 0x203731; } // Packers Green
        if (team.equals("HOU")) { return 0x03202F; } // Texans Deep Steel Blue
        if (team.equals("IND")) { return 0x002C5F; } // Colts Blue
        if (team.equals("JAX")) { return 0x006778; } // Jaguars Teal
        if (team.equals("KC"))  { return 0xE31837; } // Chiefs Red
        if (team.equals("LV"))  { return 0x708090; } // Raiders Slate/Silver
        if (team.equals("LAC")) { return 0x0080C6; } // Chargers Powder Blue
        if (team.equals("LAR")) { return 0x003594; } // Rams Royal Blue
        if (team.equals("MIA")) { return 0x008E97; } // Dolphins Aqua
        if (team.equals("MIN")) { return 0x4F2683; } // Vikings Purple
        if (team.equals("NE"))  { return 0x002244; } // Patriots Navy
        if (team.equals("NO"))  { return 0xD3BC8D; } // Saints Gold
        if (team.equals("NYG")) { return 0x0B2265; } // Giants Blue
        if (team.equals("NYJ")) { return 0x125740; } // Jets Green
        if (team.equals("PHI")) { return 0x004C54; } // Eagles Midnight Green
        if (team.equals("PIT")) { return 0xFFB612; } // Steelers Gold
        if (team.equals("SF"))  { return 0xAA0000; } // 49ers Red
        if (team.equals("SEA")) { return 0x002244; } // Seahawks Navy
        if (team.equals("TB"))  { return 0xD50A0A; } // Buccaneers Red
        if (team.equals("TEN")) { return 0x0C2340; } // Titans Navy
        if (team.equals("WAS")) { return 0x5A1414; } // Commanders Burgundy
        return 0x334155; // Default Slate
    }

    // High-visibility accent color for dark OLED screens
    public static function getTeamAccent(team as String?) as Number {
        if (team == null) { return 0x94A3B8; }
        if (team.equals("BAL") || team.equals("MIN")) { return 0xC084FC; } // Bright Purple
        if (team.equals("GB") || team.equals("NYJ") || team.equals("PHI")) { return 0x4ADE80; } // Bright Neon Green
        if (team.equals("DET") || team.equals("CAR") || team.equals("LAC")) { return 0x38BDF8; } // Bright Cyan/Sky
        if (team.equals("KC") || team.equals("TB") || team.equals("ATL") || team.equals("SF") || team.equals("ARI")) { return 0xF87171; } // Bright Coral
        if (team.equals("CIN") || team.equals("CHI") || team.equals("DEN")) { return 0xFB923C; } // Bright Orange
        if (team.equals("MIA") || team.equals("JAX")) { return 0x2DD4BF; } // Bright Teal
        if (team.equals("PIT") || team.equals("NO")) { return 0xFACC15; } // Bright Yellow/Gold
        if (team.equals("LV")) { return 0xE2E8F0; } // Silver
        if (team.equals("DAL") || team.equals("BUF") || team.equals("NE") || team.equals("NYG") || team.equals("IND") || team.equals("TEN") || team.equals("SEA")) { return 0x60A5FA; } // Vibrant Blue
        return 0xE2E8F0;
    }
}
