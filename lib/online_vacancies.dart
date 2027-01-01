int seatsToFill(int seats, int members, int bots) {
  return seats > members + bots ? seats - members - bots : 0;
}
