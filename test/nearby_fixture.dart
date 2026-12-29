import 'package:preferans/engine.dart';

const nearbySochi = <String, dynamic>{
  'profile': 'sochi', 'target': 20, 'hard': false, 'stalingrad': false,
  'book_014': true, 'whist_ten': true, 'half': false, 'gentle': false,
  'return_half': false, 'second_responsible': true, 'open_lead': true,
  'kitty_bonus': true, 'reject_kitty': false, 'escape': 0, 'blind': false,
  'no_kitty_misere': false, 'shared_misere': false, 'repeat_pass': false,
  'progress': [1], 'starts': [6], 'exit_on_loss': false, 'reveal_pass': true,
  'dealer_zero': false, 'zero': 'mountain', 'penalties': false,
};

Data nearbyOffer(String room, int n) => {
  'type': 'rules', 'room': room, 'key': 'K', 'count': n, 'seat': 1,
  'peek': false, 'timed': false, 'dealer': 0,
  'rules': {...nearbySochi, if (n == 2) 'no_dummy': true},
};
