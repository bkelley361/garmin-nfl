import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class NFLTrackerApp extends Application.AppBase {

    // Deployed Cloudflare Worker URL (replace with your worker URL from .env)
    public static const PROXY_URL = "https://nfl-proxy.<your-subdomain>.workers.dev";

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        syncSettings();

        // Register background temporal event (Garmin's minimum interval)
        if (Toybox.System has :ServiceDelegate) {
            Background.registerForTemporalEvent(new Time.Duration(5 * 60));
        }
    }

    function onStop(state as Dictionary?) as Void {
    }

    // Called automatically when user edits settings in Garmin Connect Mobile
    function onSettingsChanged() as Void {
        syncSettings();

        // Re-sort cached games with newly chosen favorite team
        var games = Storage.getValue("games") as Array<Dictionary>?;
        if (games != null && games.size() > 0) {
            var fav = NFLTheme.getFavoriteTeam();
            var sorted = NFLTheme.sortGamesWithFavorite(games, fav);
            Storage.setValue("games", sorted);
        }

        WatchUi.requestUpdate();
    }

    // Synchronize settings from Garmin Connect Mobile properties into Storage
    private function syncSettings() as Void {
        if (Application has :Properties && Properties has :getValue) {
            try {
                var propFav = Properties.getValue("favoriteTeam");
                if (propFav instanceof Number) {
                    var n = propFav as Number;
                    var code = NFLTheme.getTeamByIndex(n);
                    Storage.setValue("favoriteTeam", code);
                } else if (propFav instanceof String) {
                    var s = propFav as String;
                    Storage.setValue("favoriteTeam", s);
                }

                var propMode = Properties.getValue("alertMode");
                if (propMode instanceof Number) {
                    Storage.setValue("alertMode", propMode as Number);
                }
            } catch (e) {
            }
        }
    }

    // Main full-screen widget view
    function getInitialView() as [Views] or [Views, InputDelegates] {
        var view = new NFLMainView();
        return [view, new NFLMainDelegate(view)];
    }

    // Small preview card in the watch's widget/glance carousel
    (:glance)
    function getGlanceView() as [GlanceView] or [GlanceView, GlanceViewDelegate] or Null {
        return [new NFLGlanceView()];
    }

    // Background service entry point
    function getServiceDelegate() as [ServiceDelegate] {
        return [new NFLBackgroundService()];
    }

    // Triggered when background service calls Background.exit(data)
    function onBackgroundData(data as Application.PersistableType) as Void {
        if (data != null && data instanceof Array) {
            var rawGames = data as Array<Dictionary>;
            var fav = NFLTheme.getFavoriteTeam();
            var sorted = NFLTheme.sortGamesWithFavorite(rawGames, fav);
            Storage.setValue("games", sorted);
            WatchUi.requestUpdate();
        }
    }
}

function getApp() as NFLTrackerApp {
    return Application.getApp() as NFLTrackerApp;
}
