# AccelSystems CueGrid
 
A drag and drop timecode for **flux kit**. Build a light show on a timeline, sync it to a song and run it from a panel inside your game.
 
## Features
 
- Timeline with drag and drop clips, tracks, mute, beat snap, loop and undo
- Uses the effects, macros, colours, movement and faders from your flux kit presets
- Colour wheel with all flux kit colour modes
- Pyrotechnics: fireworks, haze and confetti
- Live sync: everyone on the server sees the same show
- Saving, autosave and show codes
- Import from and export to FKTC
- Comments, zoom view, and a panel you can move and scale
 
## Requirements
 
- **flux kit** in your Workspace (tested with v4.08)
- A **published** place with **API services** turned on, for saving
- FKTC is optional. You only need it to import or export FKTC shows
 
## Installation
 
1. Put `AccelSystemsCueGrid` in **Workspace**.
2. Open `cfg` and add your team to the whitelist.
3. Move or resize `panels > panel`. The GUI scales with it.
4. Publish the place, then turn on **Enable Studio Access to API Services** in Game Settings > Security.
5. Press Play, walk up to the panel and click **OPEN**.
 
## Quick start
 
1. Pick a fixture on the left. Fixtures that aren't in your place are greyed out.
2. Drag a preset onto a track. A single click adds it at the playhead instead.
3. Click the clip to edit it on the right.
4. Optional: paste an audio asset ID into **Song**. Your game needs permission to use that audio.
5. Press **PLAY**.
6. Type a show name and press **SAVE**.
 
## Controls
 
| Action | How |
|---|---|
| Move a clip | Drag its middle |
| Stretch a clip | Drag its left or right end |
| Copy a clip | Alt + drag |
| Select several | Shift + click, or drag a box over an empty area |
| Move the playhead | Click an empty spot or drag the ruler |
| Play / pause | K |
| Delete | Delete or Backspace |
| Duplicate | Ctrl + D |
| Undo / redo | Ctrl + Z / Ctrl + Y |
| Zoom the timeline | Ctrl + mouse wheel |
| Zoom the camera to the panel | F |
 
Shortcuts work while your mouse is on the panel.
 
**Moving the panel in game:** click **MOVE** and aim at the floor. **Q** and **E** turn it, a click puts it down and **X** cancels. The **-** and **+** buttons scale it.
 
## Clip types
 
| Clip | What it does |
|---|---|
| Intensity | Light on for the length of the clip, with level and snap or fade |
| Bump | One short flash |
| Effect | Effect on for the length of the clip |
| Macro | Runs once |
| Colour | Sets a colour. **THEN GO BACK** returns to the earlier colour at the end |
| Movement | Pan or tilt. **OVER LENGTH** moves slowly over the whole clip |
| Position | Runs a position you saved in flux kit |
| Speed fader | Sets a flux kit speed fader |
| Pyro | Haze and confetti stay on for the clip. Shots and fireworks fire once |
| Comment | A note. Never triggers anything |
 
### Colour modes
 
`all`, `pair`, `half`, `align`, `pixel` and `lh`. Every mode except `all` uses two colours, **A** and **B**. `lh` sets the low and high colour used by flux kit's colour effects.
 
### Comments
 
Drag **+ COMMENT** onto a track. Drag the bottom edge or the corner to cover several tracks. You can change the text size on the right.
 
## Saving and sharing
 
- **SAVE** stores the show under its name. Saving again with the same name replaces it.
- **Autosave** keeps the show you are working on and brings it back when a new server starts. If several servers run at once, the last one to autosave wins, so use **SAVE** for shows you want to keep.
- **SHOWS > SHOW CODE** turns a show into text. Paste it into CueGrid in another game and press **LOAD CODE**.
 
## FKTC
 
- **IMPORT** lists your FKTC shows and turns them into clips. A recording has no tracks, so clips are sorted by fixture and type.
- **TO FKTC** sends the show to FKTC. Import it again and you get the same tracks and clips back.
- If you edit the show in FKTC after sending it, the FKTC version is used and clips are sorted into tracks again. Clips on muted tracks are not sent.
- `lh` colour clips do not play in FKTC.
 
You can also put showfiles in the `shows` folder, and **IMPORT** will list them. Use a ModuleScript in the FKTC format or a StringValue with JSON.
 
## Settings (`cfg`)
 
| Setting | What it does |
|---|---|
| `Whitelist.enabled` | `true`: only listed people can edit. `false`: everyone can |
| `Whitelist.userIds`, `usernames` | People who can edit. The game owner always can |
| `Whitelist.group` | Group ID and lowest rank that can edit |
| `DatastoreKey` | Name of the data store. Changing it starts with an empty show list |
| `autosaveSeconds` | Seconds between autosaves |
| `pyro` | `"auto"`, `"always"` or `"off"`, see Troubleshooting |
| `canvasWidth` | Lower number means bigger buttons |
| `startClosed` | Start with the OPEN screen |
| `defaults` | BPM, length and number of tracks for a new show |
 
Players who are not whitelisted see the panel live as **VIEW ONLY**. They can zoom in but can't change anything.
 
## Folder structure
 
```
AccelSystemsCueGrid
├─ cfg          settings
├─ client       timeline editor and playback
├─ server       sync, saving and song playback
├─ lib
│  ├─ library   presets, clips, FKTC import and export
│  ├─ document  show data and show codes
│  └─ pyro      pyro player
├─ panels       the panel and its GUI
├─ remotes
├─ shows        your own showfiles to import
└─ templates    GUI pieces the editor copies
```
 
To restyle the panel, edit `panels > panel > gui` and `templates`. Don't rename anything in there, because the scripts find things by name.
 
## Troubleshooting
 
**"Flux kit was not found"**
flux kit has to be in Workspace and loaded. The panel looks for it for about a minute.
 
**The song does not load**
Check the ID and that your game has permission to use the audio.
 
**Saving does not work**
Publish the place and turn on API services.
 
**A fixture is greyed out**
It isn't in your place. Its clips can be placed, but nothing will light up.
 
**Pyro does not fire, or fires twice**
With `pyro = "auto"`, CueGrid only plays pyro when flux kit doesn't. If you see double effects, set it to `"off"`. If nothing fires, set it to `"always"`.
 
**My own effects or positions are missing**
Wait about 15 seconds after joining. CueGrid reads the list again once flux kit has loaded them.
 
## Known limits
 
- CO2 and fire are not supported yet.
- Only one song can play at a time on a server.
 
## Credits
 
Made by **AccelSystems**. flux kit is a separate product by flux and is not included.
 
