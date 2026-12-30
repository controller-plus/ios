import UIKit

/// Every setting explained in plain words: the last page of the guide (AppGuide), in the app's language.
enum SettingsGuide {
  /// Made when the page is, so it follows a change of language.
  static var sections: [(title: String, items: [(name: String, text: String)])] { [
    (tr("The ways out"), [
      (tr("End practice"), tr("Stops the practice game. While you practise, the SELECT key turns red and reads CLOSE: press it to leave.")),
      (tr("Disconnect"), tr("Leaves the game or computer you are connected to and goes back to the pairing screen.")),
      (tr("Scan a code"), tr("Opens the camera to join a game or computer by its QR code. Scanning a new code leaves the current one.")),
    ]),
    (tr("Controller"), [
      (tr("Shape"), tr("Gamepad, wheel, flight stick or Remote. Remote follows your phone's rotation 1:1, like a VR hand controller. Every mode sends ordinary controller input.")),
      (tr("Hand, Remote buttons, Remote stick"), tr("Remote only. Hand mirrors the controls for your grip. Choose one or two buttons, with an optional stick. VIEW cycles through PHONE 3D, TURN SPEED °/s and ACCELERATION g. Tap CENTER or hold it for half a second to set forward and reset aim. Tilt stays visible. Scan QR and Disconnect are in MENU.")),
      (tr("Layout"), tr("Gamepad only. Follow the game uses its layout. Two sticks adds both sticks, a D-pad, four buttons and triggers. D-pad, One stick and Two buttons offer simpler layouts.")),
      (tr("Left side, Right side, Shoulders"), tr("Gamepad only. Build your own controller: put a D-pad, a stick, two, four, six or nine buttons, or nothing under each thumb, and choose the keys on top. Changing one makes the layout your own; a game can also ask for one. Buttons with no gamepad button of their own still reach games that know them.")),
      (tr("Trigger position"), tr("With L2 and R2 on the controller. Put them beside the screen or above the shoulders, or hide them.")),
      (tr("Button letters"), tr("Follow the game uses the game’s or computer’s print. Xbox style puts A at the bottom; Nintendo style puts B there; PlayStation style draws Cross, Circle, Square and Triangle. This changes the print, not what a press does.")),
      (tr("Finish"), tr("Choose a colour from Free, Camo, Metal, Mixes, Pop, Pastel, Throwback, See-through, Materials or Alive. Classic, Brick, Graphite, Snow, Sand, Slate and Olive are free. The other shelves need Pro on this phone.")),
      (tr("Effects"), tr("Moving light on the controller body. Needs Pro on this phone. Reduce Motion in iOS Settings turns them off.")),
      (tr("Button sparks"), tr("Presses scatter pixels, stars, hearts or coins over the body. Needs Pro on this phone.")),
    ]),
    (tr("Sound and vibration"), [
      (tr("Button sound"), tr("A short sound every time you press a key: in games, in menus, in practice and before you connect. Click and Retro are free; Pro adds Bubble, Laser, Coin, Chiptune, Mechanical, Wood block, Drum kit, Typewriter, Chime and Squeaky toy. The ring / silent switch mutes it.")),
      (tr("Button vibration"), tr("A short vibration each time you press a button. Choose Light, Normal or Strong.")),
      (tr("Game rumble"), tr("Vibration the game sends, for a crash, a hit or an alert. It is separate from button vibration.")),
      (tr("Game sounds"), tr("Sounds the game plays on your phone. They are separate from the button sound.")),
    ]),
    (tr("Motion"), [
      (tr("Remote motion"), tr("MOTION turns tracking on or off, retries stopped readings, or opens this app’s Settings if permission is blocked. Drag on the glass to aim without motion. TURN SPEED °/s means degrees turned in one second. ACCELERATION g means acceleration compared with gravity; a resting phone reads about zero. X is red, Y green and Z blue. The axes stay fixed to the phone in either hand.")),
      (tr("Tilt steering"), tr("Gamepad only. Tilt the phone to move the left stick.")),
      (tr("Steering"), tr("Wheel only. Tilt the phone to steer, or drag the rim with a thumb. Tap CENTER to make the way you hold the phone straight ahead.")),
      (tr("Gas pedal"), tr("Stays: it holds where you leave it, so your right thumb is free. Returns: it goes back to zero when you let go, and the buttons move to your left thumb.")),
      (tr("Wheel turn"), tr("How far you turn the phone for full lock: 60 degrees is quick, 180 degrees is gentle.")),
      (tr("Smoothing"), tr("Steadies small hand shakes. Higher is calmer but responds a little later.")),
      (tr("Dead zone"), tr("Ignores tiny movements around straight ahead.")),
      (tr("Flying, Pitch, Sensitivity"), tr("Flight only. Tilt or drag to fly. Inverted swaps climbing and diving. Sensitivity sets how far you tilt for a full turn. LEVEL makes the way you hold the phone level.")),
    ]),
    (tr("Connection and account"), [
      (tr("Your name"), tr("Shown to the game and to the other players.")),
      (tr("Mouse & keys"), tr("Asks the computer to let this phone move its mouse and type. You approve it on the computer.")),
      (tr("Connection"), tr("How this phone is connected (your Wi-Fi, peer to peer or a relay) and the measured ping.")),
      (tr("Connection details"), tr("The last 100 connection steps, with times and short codes. Tap a status code to open the details.")),
      (tr("Report a problem"), tr("Prepares a report for hello@controller.plus. EDIT changes the text. PHOTO selects a controller picture for Mail. COPY works with your email app.")),
      (tr("Contact & desktop app"), tr("Questions and bug reports: hello@controller.plus. Controller+ for Mac, Windows and Linux lets your phone control games that accept a controller or keys. Get it at controller.plus/downloads.")),
      (tr("My computers"), tr("Computers this phone remembers. Pick one to play again, or forget it.")),
      (tr("Get Pro"), tr("Every finish, effect and sound pack, Button sparks, and the Pro network: the closest relay worldwide, up to 120 updates a second. Pro also supports Controller+.")),
      (tr("Usage data"), tr("A random install ID links app activity, purchases and install sources. Turn this off to stop sending reports.")),
      (tr("Crash reports"), tr("Off unless you turn it on. Sends crash reports, launch time, smoothness and connection speed with the random install ID, so problems can be found and fixed. Needs Usage data. Turning it off deletes reports not yet sent.")),
      (tr("Version"), tr("This app's version. A game can ask for a newer one.")),
    ]),
  ] }
}
