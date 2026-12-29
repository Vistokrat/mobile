int catchWindow(int released, int elapsed) => released == 0 ? 1 : elapsed <= 500000 ? 1 : 0;
