import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;

(:background)
class NFLBackgroundService extends System.ServiceDelegate {

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        // If unpaid during the NFL season, do not poll scores; check back in an hour
        if (!NFLPayManager.isUnlocked()) {
            scheduleNextWake(60 * 60);
            Background.exit(null);
            return;
        }

        // Fetch all NFL games, prioritizing favorite team if configured
        var url = NFLTrackerApp.PROXY_URL;
        var fav = NFLTheme.getFavoriteTeam();
        if (fav != null && fav.length() > 0 && !fav.equals("NONE")) {
            url += "?fav=" + fav;
        }

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        Communications.makeWebRequest(url, null, options, method(:onReceive));
    }

    function onReceive(responseCode as Number, data as Dictionary or String or Null) as Void {
        if (responseCode == 200 && data != null && data instanceof Dictionary) {
            var newGames = data["games"] as Array<Dictionary>?;
            if (newGames != null && newGames.size() > 0) {
                // Check all games for score changes and turnovers to trigger watch notifications
                checkAllScoreChanges(newGames);

                // Sort games prioritizing favorite team so storage always has the primary game at index 0
                var favTeam = NFLTheme.getFavoriteTeam();
                var sortedGames = NFLTheme.sortGamesWithFavorite(newGames, favTeam);

                // Commit updated games directly to storage so subsequent background runs
                // have the latest baseline to detect subsequent scores/turnovers
                Storage.setValue("games", sortedGames);

                // Read server-calculated smart battery polling directive
                var nextSec = 300;
                var pollInfo = data["poll"] as Dictionary?;
                if (pollInfo != null && pollInfo["nextPollSeconds"] != null) {
                    var n = pollInfo["nextPollSeconds"];
                    if (n instanceof Number) {
                        nextSec = n as Number;
                    }
                } else {
                    // Fallback: check if ANY game is currently live
                    var anyLive = false;
                    for (var i = 0; i < sortedGames.size(); i++) {
                        var st = sortedGames[i]["state"];
                        if (st != null && st.equals("in")) {
                            anyLive = true;
                            break;
                        }
                    }
                    nextSec = anyLive ? (5 * 60) : (60 * 60);
                }

                // Schedule next wake-up
                scheduleNextWake(nextSec);

                Background.exit(sortedGames);
                return;
            }
        }

        // On error or no games returned, back off to 60 minutes
        scheduleNextWake(60 * 60);
        Background.exit(null);
    }

    // Garmin minimum temporal event interval is 5 minutes (300 sec)
    private function scheduleNextWake(seconds as Number) as Void {
        if (Toybox.System has :ServiceDelegate) {
            if (seconds < 300) {
                seconds = 300;
            }
            Background.registerForTemporalEvent(new Time.Duration(seconds));
        }
    }

    private function getScore(scoreVal as Object?) as Number {
        if (scoreVal instanceof Number) {
            return scoreVal as Number;
        } else if (scoreVal != null) {
            var n = scoreVal.toString().toNumber();
            if (n != null) { return n; }
        }
        return 0;
    }

    // Inspects EVERY game in the NFL slate to detect score changes and turnovers.
    // Intelligently formats notifications to avoid multi-game batch overload.
    private function checkAllScoreChanges(newGames as Array<Dictionary>) as Void {
        var oldGames = Storage.getValue("games") as Array<Dictionary>?;
        if (oldGames == null || oldGames.size() == 0) {
            return;
        }

        var favTeam = NFLTheme.getFavoriteTeam();
        var alertMode = NFLTheme.getAlertMode(); // 0: FAV_ONLY, 1: SMART_DIGEST, 2: SCORES_ONLY, 3: ALL_EVENTS
        var hasFav = (favTeam != null && favTeam.length() > 0 && !favTeam.equals("NONE"));

        // Build a lookup map of previous game states by game ID
        var oldMap = {} as Dictionary;
        for (var i = 0; i < oldGames.size(); i++) {
            var og = oldGames[i];
            if (og != null && og["id"] != null) {
                oldMap.put(og["id"].toString(), og);
            }
        }

        var favEvents = [] as Array<Dictionary>;
        var otherEvents = [] as Array<Dictionary>;

        // Compare each game against previous state
        for (var j = 0; j < newGames.size(); j++) {
            var cur = newGames[j];
            if (cur == null || cur["id"] == null) {
                continue;
            }

            var curId = cur["id"].toString();
            if (!oldMap.hasKey(curId)) {
                continue;
            }

            var prev = oldMap.get(curId) as Dictionary;
            var awayScoreCur = getScore(cur["awayScore"]);
            var awayScorePrev = getScore(prev["awayScore"]);
            var homeScoreCur = getScore(cur["homeScore"]);
            var homeScorePrev = getScore(prev["homeScore"]);

            var awayDiff = awayScoreCur - awayScorePrev;
            var homeDiff = homeScoreCur - homeScorePrev;

            var away = (cur["away"] != null) ? cur["away"].toString() : "AWY";
            var home = (cur["home"] != null) ? cur["home"].toString() : "HME";

            var isCurFav = (hasFav && (away.equals(favTeam) || home.equals(favTeam)));

            // 1. SCORE CHANGE DETECTED
            if (awayDiff > 0 || homeDiff > 0) {
                var scoringTeam = (awayDiff > 0) ? away : home;
                var diff = (awayDiff > 0) ? awayDiff : homeDiff;
                var eventType = "SCORE";
                if (diff == 6 || diff == 7 || diff == 8) {
                    eventType = "TD";
                } else if (diff == 3) {
                    eventType = "FG";
                } else if (diff == 2) {
                    eventType = "SAFETY";
                }

                var desc = "";
                var clock = "";
                var ls = cur["lastScore"] as Dictionary?;
                if (ls != null) {
                    if (ls["desc"] != null) {
                        desc = ls["desc"].toString();
                    }
                    if (ls["clock"] != null) {
                        clock = ls["clock"].toString();
                    }
                }

                var ev = {
                    "isFav" => isCurFav,
                    "isScore" => true,
                    "team" => scoringTeam,
                    "type" => eventType,
                    "away" => away,
                    "awayScore" => awayScoreCur,
                    "home" => home,
                    "homeScore" => homeScoreCur,
                    "desc" => desc,
                    "clock" => clock
                };

                if (isCurFav) {
                    favEvents.add(ev);
                } else {
                    otherEvents.add(ev);
                }
            }

            // 2. NEW TURNOVER DETECTED (skip if SCORES_ONLY mode)
            if (alertMode != 2) {
                var curTo = cur["lastTurnover"] as Dictionary?;
                if (curTo != null && curTo["id"] != null) {
                    var curToId = curTo["id"].toString();
                    var prevTo = prev["lastTurnover"] as Dictionary?;
                    var prevToId = (prevTo != null && prevTo["id"] != null) ? prevTo["id"].toString() : "";

                    if (!curToId.equals(prevToId) && curToId.length() > 0) {
                        var toType = (curTo["type"] != null) ? curTo["type"].toString() : "TO";
                        var toTag = toType.equals("INTERCEPTION") ? "INT" : (toType.equals("FUMBLE") ? "FUM" : "TO");
                        var toDesc = (curTo["desc"] != null) ? curTo["desc"].toString() : "";
                        var toTeam = (curTo["team"] != null) ? curTo["team"].toString() : "";
                        var toClock = (curTo["clock"] != null) ? curTo["clock"].toString() : "";

                        var toEv = {
                            "isFav" => isCurFav,
                            "isScore" => false,
                            "team" => toTeam,
                            "type" => toTag,
                            "away" => away,
                            "awayScore" => awayScoreCur,
                            "home" => home,
                            "homeScore" => homeScoreCur,
                            "desc" => toDesc,
                            "clock" => toClock
                        };

                        if (isCurFav) {
                            favEvents.add(toEv);
                        } else {
                            otherEvents.add(toEv);
                        }
                    }
                }
            }
        }

        // Filtering: If FAV_ONLY mode is active and user has a favorite team, drop all other events
        if (alertMode == 0 && hasFav) {
            otherEvents = [] as Array<Dictionary>;
        }

        // In SMART_DIGEST mode, if there are scoring plays, suppress non-favorite turnovers
        // so multiple games don't flood the watch with minor turnover notes
        if (alertMode == 1 && otherEvents.size() > 0) {
            var hasAnyScore = (favEvents.size() > 0);
            if (!hasAnyScore) {
                for (var s = 0; s < otherEvents.size(); s++) {
                    if (otherEvents[s]["isScore"]) {
                        hasAnyScore = true;
                        break;
                    }
                }
            }
            if (hasAnyScore) {
                var scoresOnlyOther = [] as Array<Dictionary>;
                for (var o = 0; o < otherEvents.size(); o++) {
                    if (otherEvents[o]["isScore"]) {
                        scoresOnlyOther.add(otherEvents[o]);
                    }
                }
                otherEvents = scoresOnlyOther;
            }
        }

        var totalEvents = favEvents.size() + otherEvents.size();
        if (totalEvents == 0) {
            return;
        }

        // -------------------------------------------------------------
        // FORMAT NOTIFICATION TO ELIMINATE CLUTTER & BATCH OVERLOAD
        // -------------------------------------------------------------
        var alertText = "";

        // SCENARIO 1: Exactly 1 event occurred
        if (totalEvents == 1) {
            var single = (favEvents.size() > 0) ? favEvents[0] : otherEvents[0];
            var isF = single["isFav"] as Boolean;
            var isSc = single["isScore"] as Boolean;
            var sTeam = single["team"].toString();
            var sType = single["type"].toString();
            var sAwy = single["away"].toString();
            var sAwySc = single["awayScore"].toString();
            var sHme = single["home"].toString();
            var sHmeSc = single["homeScore"].toString();
            var sDesc = single["desc"].toString();
            var sClock = single["clock"].toString();

            var prefix = isF ? "* " : "";

            if (isSc) {
                var label = sType.equals("TD") ? "TOUCHDOWN" : (sType.equals("FG") ? "FIELD GOAL" : (sType.equals("SAFETY") ? "SAFETY" : "SCORE"));
                alertText = prefix + label + " " + sTeam + "!\n";
                alertText += sAwy + " " + sAwySc + " - " + sHme + " " + sHmeSc;
                if (sClock.length() > 0) {
                    alertText += " (" + sClock + ")";
                }
                if (sDesc.length() > 0) {
                    alertText += "\n" + sDesc;
                }
            } else {
                var toLabel = sType.equals("INT") ? "INTERCEPTION" : (sType.equals("FUM") ? "FUMBLE" : "TURNOVER");
                alertText = prefix + toLabel + "!\n";
                if (sDesc.length() > 0) {
                    alertText += sDesc + "\n";
                } else if (sTeam.length() > 0) {
                    alertText += sTeam + " " + toLabel + "\n";
                }
                alertText += sAwy + " vs " + sHme;
            }

        // SCENARIO 2: Multiple events occurred, including Favorite Team
        } else if (favEvents.size() > 0) {
            var fev = favEvents[0];
            var fTeam = fev["team"].toString();
            var fType = fev["type"].toString();
            var fAwy = fev["away"].toString();
            var fAwySc = fev["awayScore"].toString();
            var fHme = fev["home"].toString();
            var fHmeSc = fev["homeScore"].toString();
            var fDesc = fev["desc"].toString();

            alertText = "* " + fTeam + " " + fType + "! " + fAwy + " " + fAwySc + "-" + fHme + " " + fHmeSc + "\n";
            if (fDesc.length() > 0) {
                alertText += fDesc + "\n";
            }

            if (otherEvents.size() > 0) {
                alertText += "Other scores:\n";
                var maxOther = (otherEvents.size() > 2) ? 2 : otherEvents.size();
                for (var k = 0; k < maxOther; k++) {
                    var oe = otherEvents[k];
                    alertText += "- " + oe["away"] + " " + oe["awayScore"] + "-" + oe["home"] + " " + oe["homeScore"] + " (" + oe["type"] + ")\n";
                }
                if (otherEvents.size() > maxOther) {
                    alertText += "+" + (otherEvents.size() - maxOther) + " more";
                }
            }

        // SCENARIO 3: Multiple events occurred across other games (Clean Scoreboard Digest)
        } else {
            alertText = "NFL Scores (" + totalEvents + " games):\n";
            var maxShow = (otherEvents.size() > 3) ? 3 : otherEvents.size();
            for (var m = 0; m < maxShow; m++) {
                var oev = otherEvents[m];
                alertText += "- " + oev["away"] + " " + oev["awayScore"] + "-" + oev["home"] + " " + oev["homeScore"] + " (" + oev["type"] + ")";
                if (m < maxShow - 1) {
                    alertText += "\n";
                }
            }
            if (otherEvents.size() > maxShow) {
                alertText += "\n+" + (otherEvents.size() - maxShow) + " more in app";
            }
        }

        // Safety limit: Garmin wake dialog character limit
        if (alertText.length() > 230) {
            alertText = alertText.substring(0, 227) + "...";
        }

        // requestApplicationWake vibrates the watch and shows the pop-up on the watch face
        if (Background has :requestApplicationWake) {
            Background.requestApplicationWake(alertText);
        }
    }
}
