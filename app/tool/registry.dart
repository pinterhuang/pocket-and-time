import '../lib/core/game_core.dart';
import '../lib/core/piezo.dart';
import '../lib/games/astro_sweeper/astro_sweeper_game.dart';
import '../lib/games/cat_and_mouse/cat_and_mouse_game.dart';
import '../lib/games/fire_brigade/fire_brigade_game.dart';
import '../lib/games/octo_chef/octo_chef_game.dart';
import '../lib/games/mecha_boxing/mecha_boxing_game.dart';
import '../lib/games/pearl_diver/pearl_diver_game.dart';
import '../lib/games/phantom_maze/phantom_maze_game.dart';
import '../lib/games/star_fortress/star_fortress_game.dart';

GameCore makeGame(String key, ToneOutput out, HostEvents host, RandomFn random, DateTime Function() clock) {
  switch (key) {
    case 'cat':
      return CatAndMouseGame(sound: CatSound(out), host: host, random: random, clock: clock);
    case 'chef':
      return OctoChefGame(sound: ChefSound(out), host: host, random: random, clock: clock);
    case 'fire':
      return FireBrigadeGame(sound: FireSound(out), host: host, random: random, clock: clock);
    case 'diver':
      return PearlDiverGame(sound: DiverSound(out), host: host, random: random, clock: clock);
    case 'astro':
      return AstroSweeperGame(sound: AstroSound(out), host: host, random: random, clock: clock);
    case 'fortress':
      return StarFortressGame(sound: FortressSound(out), host: host, random: random, clock: clock);
    case 'maze':
      return PhantomMazeGame(sound: MazeSound(out), host: host, random: random, clock: clock);
    case 'boxing':
      return MechaBoxingGame(sound: BoxingSound(out), host: host, random: random, clock: clock);
  }
  throw ArgumentError('unknown game $key');
}
