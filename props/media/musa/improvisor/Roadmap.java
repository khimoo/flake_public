import imp.ImproVisor;
import imp.data.advice.Advisor;
import imp.roadmap.RoadMap;
import imp.roadmap.brickdictionary.*;
import imp.roadmap.cykparser.CYKParser;
import imp.util.Preferences;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.stream.Collectors;
import polya.*;

/**
 * 標準入力のコード進行を Impro-Visor で分析し、JSON で出力する。
 * 入力は1行に1コードで「名前 長さ(120 = 4分音符)」。セクションの最後の行には「 end」を付ける。
 * 出力の blocks の数値と、keys の from・to は、入力のコードの番号（0 から）。
 */
class Roadmap {
  static List<ChordBlock> chords = new ArrayList<>();
  static int leaf = 0;

  static String json(Block block) {
    if (!(block instanceof Brick)) {
      if (!block.getName().equals(chords.get(leaf).getName())) throw new IllegalStateException("chord order: " + block.getName());
      return String.valueOf(leaf++);
    }
    String inner = block.getSubBlocks().stream().map(Roadmap::json).collect(Collectors.joining(","));
    return "{\"name\":" + quote(block.getName()) + ",\"type\":" + quote(block.getType())
        + ",\"key\":" + quote(block.getKeyName()) + ",\"mode\":" + quote(block.getMode()) + ",\"blocks\":[" + inner + "]}";
  }

  static String quote(String s) {
    return '"' + s.replace("\\", "\\\\").replace("\"", "\\\"") + '"';
  }

  static String keys(RoadMap map) {
    List<String> out = new ArrayList<>();
    int next = 0;
    for (KeySpan span : map.getKeyMap()) {
      int from = next;
      long rest = span.getDuration();
      while (rest > 0) rest -= chords.get(next++).getDuration();
      if (rest < 0) throw new IllegalStateException("a key changes inside a chord");
      if (next > from) out.add("{\"key\":" + quote(BrickLibrary.keyNumToName(span.getKey())) + ",\"mode\":" + quote(span.getMode())
          + ",\"from\":" + from + ",\"to\":" + (next - 1) + "}");
    }
    return String.join(",", out);
  }

  public static void main(String[] args) throws Exception {
    Preferences.loadPreferences();
    File vocabulary = ImproVisor.getVocabDirectory();
    Polylist rules = new Polylist();
    try (InputStream file = new FileInputStream(new File(vocabulary, "My.voc"))) {
      Tokenizer tokens = new Tokenizer(file);
      tokens.slashSlashComments(true);
      tokens.slashStarComments(true);
      for (Object rule; (rule = tokens.nextSexp()) != Tokenizer.eof; ) if (rule instanceof Polylist) rules = rules.cons(rule);
    }
    // コードとブリックの読み込みが、ここで登録するコード名の一覧を参照する。
    new Advisor().setRules(rules.reverse());

    BufferedReader in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
    for (String line; (line = in.readLine()) != null; ) {
      String[] field = line.split(" ");
      ChordBlock chord = new ChordBlock(field[0], Integer.parseInt(field[1]));
      if (chord.getChord().getChordSymbol() == null) throw new IllegalArgumentException("unknown chord: " + field[0]);
      if (field.length > 2) chord.setSectionEnd(Block.SECTION_END);
      chords.add(chord);
    }

    BrickLibrary bricks = new BrickLibrary();
    bricks.processDictionary(new File(vocabulary, "My.dictionary").getPath());
    CYKParser parser = new CYKParser();
    parser.createRules(bricks);

    RoadMap map = new RoadMap(parser.parse(new ArrayList<Block>(chords), bricks));
    map.process();
    String blocks = map.getBlocks().stream().map(Roadmap::json).collect(Collectors.joining(","));
    if (leaf != chords.size()) throw new IllegalStateException("chords lost");
    String joins = map.getJoins().stream().map(Roadmap::quote).collect(Collectors.joining(","));
    System.out.println("{\"blocks\":[" + blocks + "],\"keys\":[" + keys(map) + "],\"joins\":[" + joins + "]}");
  }
}
