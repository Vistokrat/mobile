int dealSlot(int round, int hand, int card) {
  return round >= 2 ? round * 6 + hand * 2 + card + 2 : round * 6 + hand * 2 + card;
}
