# Flotilla
Turn-based naval strategy game inspired by Battleship and XCOM and written in Godot

#### Note
I first started this project back in 2022, doing all the programming myself. Over the next few years I lost interest in it due to the proliferation of LLM coding tools making it feel pointless. I've come around a bit since then from using Claude at work. It's not the same as it was and it's never going to be, but I'm actually having fun with it again and finally able to make progress on things that I quite frankly didn't possess the Godot expertise to make much headway on. All art is still human-created and credited below, but the vast majority of the code from commits from 2026 onwards will be written by Claude.

Basic gameplay is similar to Battleship, with some exceptions:
- Rather than a 10x10 rectangular grid, each player places their ships on a 15x15 hexagonal grid. Ships can be placed diagonally.
- Rather than starting with one of each ship, each player is alloted a certain amount of points to purchase ships, and can choose their own fleet composition.
- Some tiles (at least five per side) are island tiles where ships are not allowed to go. Coastal batteries can be placed on these tiles.
- Every ship is allowed to fire at least once per turn.
- Every ship is allowed to move at least one tile or rotate at least 60° per turn, unless more than 50% damaged.
- Most ships have a special ability that can be used after a cooldown period.
- Player 2 moves second, so any of their cooldowns of three turns or more starts the game one turn shorter.
- Most ships have a passive ability that improves their effectiveness.
- Some ships have a second special ability to really mix things up.
- Some ships have drawbacks that reduce their effectiveness under specific conditions.
- A fleet with no armed ships left (only supply tenders) has lost.
- A fleet down to its last two armed ships can no longer hide: at the start of each of its opponent's turns, each of those ships gives away its rough position, as a contact on a patch of nineteen hexes that includes one of its own. Supply tenders don't count, and don't give themselves away.

### Ship Classes
##### Coastal Battery
- Weapon: Big Guns
- Size: 1
- Points Cost: 2
- Special Ability: None
- Passive Ability: Must be hit eight times to destroy
- Drawbacks: Can only be placed on island tiles, reveals itself when it fires, cannot move, no more than three per fleet

##### Corvette
- Weapon: Deck Gun
- Size: 2
- Points Cost: 2
- Special Ability: None
- Passive Ability: One extra hex of movement if starting turn next to an island tile
- Drawbacks: Has a 75% chance of sinking if hit in either hex

##### Destroyer
- Weapon: Anti-Ship Missiles
- Size: 3
- Points Cost: 3
- Special Ability: (ASW Strike - 3 turns) Select a hex on opponent's board; if the hex or any of its direct neighbors contacts an enemy submarine, sink it instantly (does not affect ships)
- Secondary Ability: (Lay Mine - 3 turns) Select a hex on opponent's board to place a mine; if any ships move over that tile, they will take a hit in a random undamaged hex
- Passive Ability: None
- Drawbacks: None

##### Submarine
- Weapon: Torpedo
- Size: 3
- Points Cost: 3
- Special Ability: (Nuclear Strike - 6 turns) Select a hex on opponent's board; instantly sinks any unit it hits directly and damages all hexes within two hexes of central hex
- Secondary Ability: (Sonar Pulse - 1 turn) Select a hex on opponent's board; reveals the whole of any ship or submarine (but not coastal batteries) with a hex on that hex or its direct neighbors, and gives away the submarine's rough position (a patch of nineteen hexes that includes one of its own)
- Passive Ability: Can only be hit by surface units on center hex
- Drawbacks: Sinks when any hex is hit by a mine, ASW strike, or another sub, sinks instantly when hit in center hex by surface unit, cannot shoot at island tiles except with Nuclear Strike

##### Cruiser
- Weapon: Anti-Ship Missiles
- Size: 3
- Points Cost: 3
- Special Ability: (EW Strike - 3 turns) Select a hex on opponent's board; prevents all units within two hexes of central hex from firing next turn and either resets or adds five to their special and secondary ability cooldowns, whichever is less
- Passive Ability: Has a 50% chance of intercepting incoming attacks from destroyers, cruisers, and aircraft carriers on hexes within two hexes of itself, has a 25% chance of intercepting incoming Nuclear Strike (an intercepted Nuclear Strike has no effect)
- Drawbacks: None

##### Supply Tender
- Weapon: None
- Size: 3
- Points Cost: 3
- Special Ability: (UNREP - 3 turns) Completely heal one of our ships within two hexes (not itself); restores a Coastal Battery's HP
- Passive Ability: Ships within two hexes of it at the start of their turn count their ability cooldowns down an extra turn (only once, however many tenders are in reach); if damaged, heals one hex every ten turns
- Drawbacks: Loses 2 AP per turn when damaged

##### Battleship
- Weapon: Big Guns
- Size: 4
- Points Cost: 4
- Special Ability: (Salvo - 3 turns) Shoot one central hex and damage whatever it contains as well as all of its immediate neighbors
- Passive Ability: Armor grants 25% chance of any hit against it not counting
- Drawbacks: None

##### Aircraft Carrier
- Weapon: F-35
- Size: 5
- Points Cost: 5
- Special Ability: (Recon Flight - 2 turns) Reveals the whole of any ship with a hex in two rows of the opponent's board (the one chosen and the next), except for submarines
- Passive Ability: Can use two attacks in one turn, and has 6 AP rather than 4, so it can still move after them
- Drawbacks: If at least three hexes are damaged, can only use one attack move per turn

##### Credits

###### Graphics
- [Antony Christian Sumakud](https://opengameart.org/content/sea-warfare-set-ships-and-more) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Hugo Locurcio](https://github.com/Calinou/kenney-particle-pack) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [sbed](https://opengameart.org/content/95-game-icons) [(CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/deed.en)
- [Lorc](https://lorcblog.blogspot.com/) [(CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/deed.en)
- [Delapouite](https://delapouite.com/) [(CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/deed.en)
- [Japan Maritime Self-Defense Force](https://www.mod.go.jp/msdf/) [(CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/deed.en)
- [David Newton](https://commons.wikimedia.org/wiki/File:Ensign_of_France.svg) [(CC BY-SA 3.0)](https://creativecommons.org/licenses/by-sa/3.0/deed.en)
- [Nicolae Berbece (Xelu)](https://thoseawesomeguys.com/prompts/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Wikimedia Commons](https://commons.wikimedia.org/) [(Public domain)](https://commons.wikimedia.org/wiki/Commons:Public_domain)
- Ryan Succo

###### Sound
- [Iwan Gabovitch](https://opengameart.org/content/tiny-naval-battle-sounds-set) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [yd](https://opengameart.org/content/war-on-water-sndfx) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Kenney](https://www.kenney.nl/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [BananaMilkshake](https://freesound.org/s/632703/) [(CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/deed.en)
- [SamsterBirdies](https://www.samsterbirdies.com/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Jason Lee](https://freesound.org/people/jasonlee3071/sounds/624588/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Benboncan](https://freesound.org/people/Benboncan/sounds/61304/?) [(CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/deed.en)
- [Sheyvan](https://freesound.org/people/Sheyvan/packs/26842/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Thimras](https://opengameart.org/content/ship-sinking) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [David Dumais](https://pixabay.com/sound-effects/large-underwater-explosion-190270/) [(Pixabay Content License)](https://pixabay.com/service/license-summary/)
- [DeevDaRabbit](https://freesound.org/people/DeevDaRabbit/sounds/636717/) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)

###### Music
- [Matthew Pablo](https://opengameart.org/content/blackmoor-tides-epic-pirate-battle-theme) [(CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/deed.en)
- [yd](https://opengameart.org/content/enemy-ship-approaching) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)
- [Jonathan Shaw](https://opengameart.org/content/cant-stop-winning-rpg-orchestral-essentials-battle-victory-music) [(CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/deed.en)
- [Eldritch Grim](https://opengameart.org/content/the-sad-battle) [(CC0 1.0)](https://creativecommons.org/publicdomain/zero/1.0/)

###### Programming
- Ryan Succo
- [Claude Code](https://claude.ai)
- [Ricardo Subtil](https://github.com/rsubtil/controller_icons) [(MIT)](https://opensource.org/license/mit)
