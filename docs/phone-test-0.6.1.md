# Phone test: E-LIKAS 0.6.1+12 (offline directions, offline map, Mayon strip)

Try these on a real phone with the release APK, against production
(backend `docs/road-network.md`). Each line is one thing to do and what you
should see.

## Offline data (first run online)

- [ ] Open the app on Wi-Fi or mobile data and wait a minute. Settings >
      Offline Data > "Offline map and directions" shows "Map of Ligao saved
      (version 20261202)" and "Roads for walking directions: 2182 km".
- [ ] Close and open the app again online: nothing downloads again (the
      road network answers 304; the basemap version is the same).
- [ ] "Check for map updates" spins briefly and the lines stay the same.

## Directions (turn on airplane mode for these)

- [ ] Home > a safe center > the Directions button: the in-app "Walking
      directions" screen opens (no Google Maps), with the route drawn in
      sienna on the map, the distance in big letters, "about N min walk",
      "About N m to the road" and the OpenStreetMap note in blue italics.
- [ ] Centers list, Center details, Nearest center and the map's center
      sheet: every "Get directions" opens the same screen.
- [ ] Nearest center: the centers are in walking order (the list says
      "1.4 km walk · 19 min"), not straight-line order.
- [ ] Abella Barangay Hall, Bacong Barangay Hall or Bacong Elementary
      School: "This center's map location looks wrong; ask the barangay."
      and no route.
- [ ] A center with no map location: "This center has no map location
      yet, so there is no route."
- [ ] Location turned off: the route starts from the middle of the
      barangay picked earlier, or the screen asks to turn on location;
      "Refresh location" after turning it on draws the route from the
      phone.

## Offline map

- [ ] Airplane mode, Map tab: the map of Ligao still shows (paper, ink
      roads, blue water), with "© OpenStreetMap contributors, Natural
      Earth; Protomaps" along the bottom. Zooming past street level still
      shows it (drawn larger).
- [ ] Dark mode (Settings > Theme): the offline map turns dark too.
- [ ] Fresh install, airplane mode from the start: the map shows the
      barangay outlines (dashed) and, once the roads were downloaded,
      the roads; never an empty grey map.
- [ ] Online again: the usual street tiles come back.

## Mayon strip

- [ ] With Mayon at Alert Level 0 and no evacuation order: no navy strip.
- [ ] CSWDO sets Mayon to Alert Level 1 or higher on the web: after a
      refresh (or reopening the app) the navy strip shows the yellow
      "MAYON ALERT LEVEL n" chip and the PHIVOLCS wording.
- [ ] Airplane mode: the strip still shows the saved level, with "Last
      updated".
- [ ] Set it back to 0: the strip goes away (unless an evacuation is
      ordered, which keeps the strip with its own line).
