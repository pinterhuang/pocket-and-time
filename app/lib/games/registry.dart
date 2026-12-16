import '../core/game_core.dart';
import '../core/piezo.dart';
import '../games/astro_sweeper/astro_sweeper_game.dart';
import '../games/cat_and_mouse/cat_and_mouse_game.dart';
import '../games/fire_brigade/fire_brigade_game.dart';
import '../games/octo_chef/octo_chef_game.dart';
import '../games/mecha_boxing/mecha_boxing_game.dart';
import '../games/pearl_diver/pearl_diver_game.dart';
import '../games/phantom_maze/phantom_maze_game.dart';
import '../games/star_fortress/star_fortress_game.dart';

GameCore makeGame(String key, ToneOutput out, HostEvents host, RandomFn random, DateTime Function() clock,
    {int highScore = 0, void Function(int)? onSaveHighScore, void Function()? onUiChanged}) {
  switch (key) {
    case 'cat':
      return CatAndMouseGame(sound: CatSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'chef':
      return OctoChefGame(sound: ChefSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'fire':
      return FireBrigadeGame(sound: FireSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'diver':
      return PearlDiverGame(sound: DiverSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'astro':
      return AstroSweeperGame(sound: AstroSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'fortress':
      return StarFortressGame(sound: FortressSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'maze':
      return PhantomMazeGame(sound: MazeSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
    case 'boxing':
      return MechaBoxingGame(sound: BoxingSound(out), host: host, random: random, clock: clock, highScore: highScore, onSaveHighScore: onSaveHighScore, onUiChanged: onUiChanged);
  }
  throw ArgumentError('unknown game $key');
}
