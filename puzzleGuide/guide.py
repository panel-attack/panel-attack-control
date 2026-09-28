"""What Esme says about each puzzle.

The rules the writing follows: explain a concept the first time it turns up and never again; give a
puzzle its own note only when it asks for something the one before it did not; and always say what
a set is for, because "clear the board" is the rule, not the lesson.

Structure: categories hold sets, a set holds a range of puzzle numbers, and `notes` holds the
handful of puzzles inside that range that introduce something.
"""

CATEGORIES = [
{
 "name": "Classic",
 "blurb": "Sixty boards, a fixed number of moves, and one rule: leave nothing behind. These are "
          "puzzles rather than practice - there is exactly one answer and you are allowed to think "
          "as long as you like.",
 "sets": [
  {
   "name": "Classic Set 1", "path": "classic/set-1", "count": 10,
   "intro": "First things first! Your cursor holds two panels side by side, and pressing swap "
            "trades them. That is the whole of what you can do - everything else in this guide is "
            "a consequence of it. Three of a color in a line, across or down, pops. Clear every "
            "panel on the board and the puzzle is yours.",
   "notes": {
     1: "One swap, three hearts in a row. Sparkle time!",
     2: "Four at once. Anything bigger than three is a <b>combo</b>, written +4, +5 and so on. "
        "Here it just means fewer swaps, but keep it in mind for later: in a real match a three "
        "sends your opponent nothing at all, and four is where damage starts.",
     3: "Look at the shape before you move: the swap finishes a column of one color <i>and</i> a "
        "column of the other, both in the same instant. One swap, two runs, six panels. That "
        "little trick is the whole idea behind half of this guide.",
     4: "Ten panels from one swap. Two tall columns crossing at the row you touch.",
     5: "Now something new happens. The match pops, the panels above it fall into place, and they "
        "match too - that is a <b>chain</b>, written x2. You did not make the second match; you "
        "arranged for it and let go.",
     7: "A swap can also set off two separate matches that are nothing to do with each other. "
        "Panels only move sideways when you swap them, so the third panel of a run nearly always "
        "arrives by falling.",
     10: "Three moves now. Count your colors before you start: a color needs three panels to "
         "ever pop again, so spending three of four strands the fourth and the board is lost.",
   },
  },
  {
   "name": "Classic Set 2", "path": "classic/set-2", "count": 10,
   "intro": "Same rules, more chain. Most of these want one swap that pops something and drops "
            "something else onto its match.",
   "notes": {
     4: "Two moves, and the order matters: the first swap is only preparation and clears nothing "
         "at all. Getting comfortable with a move that does not visibly help is the single biggest "
         "step up in this whole game.",
     6: "Eleven rows! Do not panic. The board is tall but the answer is small - find the one "
         "color that is one swap from three in a line and trust the fall.",
     10: "Eight panels, one swap. Two runs crossing again, and now you have to build the crossing "
         "yourself.",
   },
  },
  {
   "name": "Classic Set 3", "path": "classic/set-3", "count": 10,
   "intro": "\"Consider how many panels of each color there are and what shape they need to pop "
            "in,\" says the game, and it means it. Count first, swap second.",
   "notes": {
     4: "An x3. Each link falls onto the next, so the board does three things off one press.",
     5: "A chain and then a separate combo, from two swaps. Not everything has to happen at once "
         "to count.",
     7: "Eight panels and a chain. When a column empties, everything above it drops a long way - "
         "plan for where it lands, not where it is.",
   },
  },
  {
   "name": "Classic Set 4", "path": "classic/set-4", "count": 10,
   "intro": "Getting hard now, and worth it. Most of these hide a chain two or three links deep.",
   "notes": {
     6: "My favorite board in the whole game. One swap. Ten links. Every color on it has been "
         "placed so that the panels falling from one match set off the next, all the way down. "
         "Watch it twice.",
     10: "Three moves and a x3, on a board with a tall thin stack on one side. Anything tall is a "
         "gift for chaining - it has the farthest to fall.",
   },
  },
  {
   "name": "Classic Set 5", "path": "classic/set-5", "count": 10,
   "intro": "A decent challenge, and the sets where two chains in one solution start to appear. "
            "Keep going - you are doing beautifully.",
   "notes": {
     5: "Five moves, and it is two complete chains, one after the other. The first tidies the "
         "board into the shape the second needs.",
     6: "Every column separated by a gap. Panels cannot cross a gap by falling, only by being "
         "swapped, so each column is nearly its own little puzzle.",
   },
  },
  {
   "name": "Classic Set 6", "path": "classic/set-6", "count": 10,
   "intro": "The final set. Four moves, deep chains, and boards that need all of it. Embrace your "
            "flaws and shine bright like the gems we are - and if one beats you, come back after "
            "the missions.",
   "notes": {
     2: "A x6 for one swap after two of preparation.",
     6: "Six links from three moves, on a board with holes in it. Falls through gaps are your "
         "friend here.",
     10: "The last one. Four moves, a x5, and every panel gone. If you can solve this you can "
         "solve anything in the classic sets.",
   },
  },
 ],
},
{
 "name": "Missions",
 "blurb": "Missions teach techniques. Each little set drills one idea until it is yours, and the "
          "boards are built so that only the technique works - there is usually a lazier way to "
          "pop three panels, and it will not finish the mission.",
 "sets": [
  {
   "name": "Beginner · Combos", "path": "missions/beginner/combos", "count": 6,
   "intro": "The goal here is not to clear the board any old how - it is to take everything in "
            "<b>one match</b>. On some of these you could pop two threes separately and think you "
            "had done it, and you would have sent your opponent absolutely nothing: three panels "
            "is worth no damage at all. A +6 is worth a great deal. That is the whole reason this "
            "set exists. The gray blocks are <b>colorless panels</b> - they never match, but they "
            "are panels: they fall, they can be swapped, and things rest on them.",
   "notes": {
     1: "One swap, and the four stars go together. Notice the shape - a line of three plus one "
         "hanging off it, finished from the side.",
     3: "The classic combo shape, and worth learning by heart. Two columns, each holding two of "
         "one color and one of the other, crossed over. One swap sorts both columns at once: six "
         "panels, one match.",
     4: "Five swaps of quiet preparation, then eight panels. None of the first four does anything "
         "you can see. That is what building looks like.",
   },
  },
  {
   "name": "Beginner · Chains", "path": "missions/beginner/chains", "count": 4,
   "intro": "A chain is panels falling after a match and matching again. Chains are the other way "
            "to do damage, and the better one: every link sends more than the last, so an x2 out "
            "of two threes beats a pair of threes that send nothing. Here is the secret the set is "
            "teaching - you build the second match <i>first</i>, sitting on top of the panels you "
            "are about to pop, and then set the whole thing off. The chain finishes without you.",
   "notes": {
     1: "The pair of circles is resting on the hearts. Pop the hearts and the circles drop next "
         "to their friend - x2, and you never touched them.",
     4: "An x3: two follow-ups stacked, the second waiting on the first. Chains are just this, "
         "over and over.",
   },
  },
  {
   "name": "Novice · Combos", "path": "missions/novice/combos", "count": 8,
   "intro": "The same crossing idea with the panels further apart, so the walking takes longer. "
            "Six swaps that clear nothing, then one that takes eight.",
   "notes": {
     4: "A tall thin stack instead of a flat board. The panels still have to meet in one place - "
         "it is just that here they arrive by falling down a column rather than sliding along a "
         "row.",
     7: "Eight swaps for a +7. Take your time; nothing on this board is in a hurry.",
   },
  },
  {
   "name": "Novice · Chains", "path": "missions/novice/chains", "count": 4,
   "intro": "Longer chains, and the first ones where you have to keep working while the board is "
            "busy. A match takes about a second to flash and pop, and everything you do in that "
            "second still counts.",
   "notes": {
     1: "A x3 where the last link is finished by hand while the first match is still flashing. "
         "That is called a <b>skill chain</b> - the chain would have stopped without you.",
   },
  },
  {
   "name": "Novice · Convert Horizontal Chains", "path": "missions/novice/convert-horizontal-chains", "count": 4,
   "intro": "Three of a color stacked in a column will pop the moment you finish them - one "
            "match, and that is that. Slide one out to the side instead and you have a pair in a "
            "row with the third arriving late: the same three panels, now worth a chain. Trading "
            "a match for a chain is almost always the better deal.",
   "notes": {
     3: "The panel you displace lands in the row below and completes the pair from the side. "
         "Vertical thinking, horizontal payoff.",
   },
  },
  {
   "name": "Novice · Earthquake Chains", "path": "missions/novice/earthquake-chains", "count": 18,
   "intro": "My favorite trick to watch. There is a shelf of panels sitting over a match; clear "
            "the match and the whole shelf drops a level, landing beside a third of its color. "
            "The chain spans two heights of the board at once - hence the name. The second half of "
            "this set does it from higher up, with further to fall.",
   "notes": {
     1: "Clear the floor, watch the ceiling come down.",
     4: "A four-panel first match, so the shelf drops with a bigger opening bang.",
     9: "The shelf is a staircase this time, and only part of it lands where you need it.",
     10: "From here on the drop is deeper - an extra empty row between the shelf and its landing. "
         "The timing changes, the idea does not.",
   },
  },
  {
   "name": "Novice · Horizontal Chain From Tower", "path": "missions/novice/horizontal-chain-from-tower", "count": 3,
   "intro": "A <b>tower</b> is a tall lonely column, and it is dangerous: it holds garbage up "
            "high, blocks your clears, and stops you raising the stack. Good news - it is also the "
            "best chain fuel on the board. Clear underneath and it comes down one row at a time, "
            "and every row that lands can be another link.",
   "notes": {
     1: "Five links out of one tower. Taking it down and attacking with it turn out to be the "
          "same move.",
     3: "Eleven rows of tower, seven links. Ten swaps, and the cursor never stops moving.",
   },
  },
  {
   "name": "Novice · Clear Puzzles 1", "path": "missions/novice/clear-puzzles-1", "count": 9,
   "intro": "Garbage! The big slabs are blocks sent by an opponent, and they only leave your board "
            "one way: match panels <b>next to</b> them and they turn into ordinary panels for you "
            "to use. That is called a <b>clear</b>. Making a match is not the hard part here - "
            "making it in the one row that touches the block is.",
   "notes": {
     1: "Walk the panels to the block, not to each other. Five swaps to put three panels under "
          "the slab.",
     3: "The panels you need are scattered in one column with colorless blocks between them. "
          "Swapping sideways into an empty space drops a panel down a row, which is how you move "
          "anything downwards at all.",
     6: "Thirty-six panels of garbage from a single +3. A match touching one part of a connected "
          "block clears all of it.",
     8: "A chain first, then the clear. The panels the chain leaves behind are what makes the "
          "clear possible.",
   },
  },
  {
   "name": "Novice · Clear Puzzles 2", "path": "missions/novice/clear-puzzles-2", "count": 8,
   "intro": "More blocks, deeper stacks, and the first boards where you have to plan the second "
            "clear before making the first.",
   "notes": {
     4: "Fifty-four panels of garbage, nine rows of it, off one +3. Find the one row that "
          "touches.",
     6: "Ten swaps and sixty garbage panels. Long walks are normal here - the board is not "
          "moving while you think.",
     8: "The stack is narrow and high with the block on top. Take the tower down and the block "
          "comes into reach.",
   },
  },
  {
   "name": "Intermediate · Chains", "path": "missions/intermediate/chains", "count": 2,
   "intro": "Two boards, eleven and nine swaps, x5 and x3. From here on the sets assume you can "
            "already build a chain and start asking for length.",
   "notes": {},
  },
  {
   "name": "Intermediate · Extended Chains", "path": "missions/intermediate/extended-chains", "count": 3,
   "intro": "Same board three times, each with one more panel placed on it, each worth one more "
            "link. A neat little demonstration that a chain is extended at the top, before you "
            "start, not rescued at the bottom.",
   "notes": {
     1: "Four links.",
     2: "One extra panel, five links.",
     3: "One more again, six links, seven swaps.",
   },
  },
  {
   "name": "Intermediate · Chains From Huge Tower", "path": "missions/intermediate/chains-from-huge-tower", "count": 3,
   "intro": "The tower chain with a great deal more tower. Each row that falls is another chance "
            "at a link, and the cursor has to be waiting where the next one lands.",
   "notes": {
     3: "Twenty-three swaps and a x14. The longest chain in the whole puzzle collection - the "
          "game calls anything past x13 a mystery chain and just shows you an x?.",
   },
  },
  {
   "name": "Intermediate · Horizontal Chain From the Side", "path": "missions/intermediate/horizontal-chain-from-the-side", "count": 2,
   "intro": "This time the links come from panels walked in from the outside columns rather than "
            "dropped from above. Twelve swaps, and most of them happen while the board is busy.",
   "notes": {},
  },
  {
   "name": "Intermediate · Pre Setup Combo Chains", "path": "missions/intermediate/pre-setup-combo-chains", "count": 1,
   "intro": "A chain whose links are combos. Chain damage and combo damage are counted separately "
            "and both arrive, so a link that takes five panels rather than three is worth far more "
            "than the two extra panels suggest. This board is arranged so that one swap sets the "
            "whole thing going.",
   "notes": {},
  },
  {
   "name": "Intermediate · Combo Chain", "path": "missions/intermediate/combo-chain", "count": 4,
   "intro": "Now build the arrangement yourself. Several swaps of preparation, then a chain whose "
            "every link is bigger than three. This is the most efficient attack in the game and it "
            "is worth the practice.",
   "notes": {
     1: "Fourteen swaps of setup. Every one of them is doing something even though nothing pops.",
   },
  },
  {
   "name": "Intermediate · Pre Setup Inserts", "path": "missions/intermediate/pre-setup-inserts", "count": 3,
   "intro": "An <b>insert</b> is swapping a panel into the space between a falling panel and the "
            "panel underneath it - you are catching the gap before it closes. These three have the "
            "board already arranged so the insert completes itself: one swap, and the panels "
            "arrive in the right order. Learn the shape here; the timing comes later.",
   "notes": {},
  },
  {
   "name": "Intermediate · Change Side Inserts", "path": "missions/intermediate/change-side-inserts", "count": 3,
   "intro": "The gap only opens on one side, so both panels of the pair have to be moved across "
            "first. Three swaps of preparation to make a one swap trick possible at all.",
   "notes": {},
  },
  {
   "name": "Intermediate · Intermediate Inserts", "path": "missions/intermediate/inserts", "count": 9,
   "intro": "Now by hand, and now it is timed. The panel goes in while the last match is still "
            "popping and the panel above is still in the air - about sixty frames of window, which "
            "is four or five presses if your cursor was already close. Do not be discouraged: this "
            "is the technique that separates good players from great ones and nobody gets it "
            "first try.",
   "notes": {
     5: "Six links off an insert. When it works it really works.",
     9: "An insert on a board with no colorless blocks to lean on - every panel here is live.",
   },
  },
  {
   "name": "Intermediate · Combo Chain Inserts", "path": "missions/intermediate/combo-chain-inserts", "count": 2,
   "intro": "Everything at once: an insert that lands into a combo, inside a chain.",
   "notes": {},
  },
  {
   "name": "Intermediate · Removes", "path": "missions/intermediate/removes", "count": 2,
   "intro": "The opposite of an insert. Pull a panel out of a stack at the right moment and what "
            "was resting on it falls into a match. The first board here needs no swap at all - "
            "just watch it. Sometimes the kindest thing you can do for a board is nothing.",
   "notes": {},
  },
  {
   "name": "Intermediate · Openers", "path": "missions/intermediate/openers", "count": 3,
   "intro": "No arrangement, no hint: this is the board a real match starts with. The job is to "
            "find the colors that are nearly lined up already and turn them into an attack. "
            "Sixteen swaps to a x7 - this is the closest the puzzles get to actually playing.",
   "notes": {},
  },
  {
   "name": "Intermediate · Clear Puzzles 1", "path": "missions/intermediate/clear-puzzles-1", "count": 8,
   "intro": "Defence with a full board underneath. The garbage is deep and the panels you need are "
            "buried in it, so most of the work is rearranging before anything pops.",
   "notes": {
     3: "A match to tidy the board, then the one that reaches the block. Order matters.",
     6: "Sixty garbage panels. The board underneath is nearly all colorless, so there is "
          "exactly one row that can ever touch.",
   },
  },
  {
   "name": "Intermediate · Clear Puzzles 2", "path": "missions/intermediate/clear-puzzles-2", "count": 3,
   "intro": "Three long ones, up to ten swaps, where the garbage comes off in more than one piece "
            "and the panels freed by the first clear are the material for the second.",
   "notes": {},
  },
  {
   "name": "Advanced · Shogun", "path": "missions/advanced/shogun", "count": 10,
   "intro": "A <b>tier</b> is a layer of panels above or between garbage. A <b>shogun</b> is when a "
            "panel from an upper tier falls and chains after the garbage beneath it is cleared - "
            "so you put the panel up there <i>before</i> you break the block, and breaking it "
            "hands you a chain for free. Ten boards of arranging the tier above first.",
   "notes": {
     1: "One swap: the clear, the garbage turning into panels, and the panel from the tier above "
          "falling into a match. All of that from one press.",
     7: "Now an x3 - the shogun feeding a second link.",
     10: "The tier above is mostly colorless, so there is precisely one panel up there that can "
          "do the job.",
   },
  },
  {
   "name": "Advanced · Transitions 1", "path": "missions/advanced/transitions-1", "count": 6,
   "intro": "A <b>transition clear</b> lines up three panels on the tier you are about to reach, "
            "so the moment this layer of garbage turns into panels, the next clear is already "
            "there. It is how a stack gets taken down layer after layer without stopping to "
            "rebuild in between. The first board needs a single swap and does the rest itself.",
   "notes": {
     2: "The same board with the panels one column over, so the transition has to be built "
          "rather than found.",
     6: "A +9 first. Big matches make big holes, and big holes are where transitions live.",
   },
  },
  {
   "name": "Advanced · Transitions 2", "path": "missions/advanced/transitions-2", "count": 3,
   "intro": "Transitions on boards with real panels either side of the garbage rather than tidy "
            "colorless filler. Same idea, much more to look at.",
   "notes": {},
  },
  {
   "name": "Advanced · Clear Puzzles 1", "path": "missions/advanced/clear-puzzles-1", "count": 8,
   "intro": "The defensive syllabus proper. Walls of garbage on a full stack, eight to fourteen "
            "swaps, and one match at the end that takes fifty or sixty panels of block off the "
            "board at once. Long walks, no rush, enormous payoff.",
   "notes": {
     1: "Forty-nine panels of garbage from a +3. Everything before it is walking.",
     3: "Fourteen swaps, a chain along the way, then sixty-six panels of block. The biggest "
          "single clear in the collection.",
   },
  },
  {
   "name": "Advanced · Clear Puzzles 2", "path": "missions/advanced/clear-puzzles-2", "count": 8,
   "intro": "The same shape with chains threaded through the middle, because on a real board you "
            "are defending and attacking with the same panels.",
   "notes": {
     5: "Two chains and then the clear - the panels each chain leaves behind are the ones the "
          "clear needs.",
   },
  },
  {
   "name": "Advanced · Clear Puzzles 3", "path": "missions/advanced/clear-puzzles-3", "count": 8,
   "intro": "Moderate on paper, twenty-odd swaps in practice. These are the ones to come back to "
            "when a real match keeps burying you.",
   "notes": {
     2: "Twenty-three swaps, a x5, and then sixty panels of garbage. A whole match in one puzzle.",
     3: "Two separate blocks with a tier of panels between them - clear the lower one and the "
          "upper one comes into reach.",
   },
  },
  {
   "name": "Advanced · Clear Puzzles 4", "path": "missions/advanced/clear-puzzles-4", "count": 10,
   "intro": "Ten boards that mix everything: shoguns off the tier above, transitions between "
            "layers, and chains in the middle of the clear.",
   "notes": {
     5: "Seventy-eight panels of garbage - nine full rows - from four swaps.",
     9: "A +6 and a chain before the block even comes into it.",
   },
  },
  {
   "name": "Advanced · Clear Puzzles 5", "path": "missions/advanced/clear-puzzles-5", "count": 6,
   "intro": "Hard ones, with garbage in layers and only a few panels free at any moment.",
   "notes": {
     4: "The clear itself chains: the panels the garbage turns into fall and match on their own. "
          "That is a <b>garbage chain</b>, and it is the most satisfying thing in the game.",
   },
  },
  {
   "name": "Advanced · Clear Puzzles 6", "path": "missions/advanced/clear-puzzles-6", "count": 4,
   "intro": "The last four, and they are the same board four times. Six rows of garbage, a thin "
            "line of panels, and four different routes through it. If you can do all four, there "
            "is nothing on a real board that will surprise you. With each cut and challenge, we "
            "emerge stronger than before!",
   "notes": {
     1: "Three swaps: a small clear, then the panels it frees chain into the rest of the wall.",
   },
  },
 ],
},
]
