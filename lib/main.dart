import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BooksApp());
}

class BooksApp extends StatelessWidget {
  const BooksApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Books App',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const RootNav(),
    );
  }
}

class RootNav extends StatefulWidget {
  const RootNav({super.key});

  @override
  State<RootNav> createState() => _RootNavState();
}

class _RootNavState extends State<RootNav> {
  int _index = 0;
  final _pages = const [HomeSearchPage(), FavoritesPage()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
          NavigationDestination(icon: Icon(Icons.favorite), label: 'Favoritos'),
        ],
        onDestinationSelected: (i) => setState(() => _index = i),
      ),
    );
  }
}

// === MODEL ===
class Book {
  final String id;
  final String title;
  final String authors; // comma-separated
  final String thumbnail; // url or empty
  final String description;
  final String publishedDate;

  Book({
    required this.id,
    required this.title,
    required this.authors,
    required this.thumbnail,
    required this.description,
    required this.publishedDate,
  });

  factory Book.fromGoogle(Map<String, dynamic> json) {
    final volumeInfo = json['volumeInfo'] ?? {};
    final imageLinks = volumeInfo['imageLinks'] ?? {};

    final authorsList = (volumeInfo['authors'] as List?)?.cast<String>() ?? [];

    return Book(
      id: (json['id'] ?? '').toString(),
      title: (volumeInfo['title'] ?? 'Sin título').toString(),
      authors: authorsList.isEmpty ? 'Autor desconocido' : authorsList.join(', '),
      thumbnail: (imageLinks['thumbnail'] ?? imageLinks['smallThumbnail'] ?? '').toString(),
      description: (volumeInfo['description'] ?? 'Sin descripción').toString(),
      publishedDate: (volumeInfo['publishedDate'] ?? 'Fecha desconocida').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'authors': authors,
        'thumbnail': thumbnail,
        'description': description,
        'publishedDate': publishedDate,
      };

  static Book fromMap(Map<String, dynamic> m) => Book(
        id: m['id'] as String,
        title: m['title'] as String,
        authors: m['authors'] as String,
        thumbnail: m['thumbnail'] as String,
        description: m['description'] as String,
        publishedDate: m['publishedDate'] as String,
      );
}

// === GOOGLE BOOKS API SERVICE ===
class BookApi {
  static const String _base = 'https://www.googleapis.com/books/v1/volumes';

  static Future<List<Book>> search(String query) async {
    final uri = Uri.parse('$_base?q=${Uri.encodeQueryComponent(query)}');
    final res = await http.get(uri);
    if (res.statusCode != 200) throw Exception('Error HTTP ${res.statusCode}');

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List?) ?? [];
    return items.map((e) => Book.fromGoogle(e as Map<String, dynamic>)).toList();
  }
}

// === LOCAL DATABASE (SQLite) ===
class FavoritesDb {
  FavoritesDb._();
  static final FavoritesDb instance = FavoritesDb._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _init();
    return _db!;
  }

  Future<Database> _init() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'favorites.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE favorites (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            authors TEXT NOT NULL,
            thumbnail TEXT NOT NULL,
            description TEXT NOT NULL,
            publishedDate TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> add(Book b) async {
    final db = await database;
    await db.insert(
      'favorites',
      b.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(String id) async {
    final db = await database;
    await db.delete('favorites', where: 'id = ?', whereArgs: [id]);
  }

  Future<bool> exists(String id) async {
    final db = await database;
    final res = await db.query('favorites', where: 'id = ?', whereArgs: [id], limit: 1);
    return res.isNotEmpty;
  }

  Future<List<Book>> all() async {
    final db = await database;
    final res = await db.query('favorites', orderBy: 'title COLLATE NOCASE ASC');
    return res.map((e) => Book.fromMap(e)).toList();
  }
}

// === UI: HOME / SEARCH ===
class HomeSearchPage extends StatefulWidget {
  const HomeSearchPage({super.key});

  @override
  State<HomeSearchPage> createState() => _HomeSearchPageState();
}

class _HomeSearchPageState extends State<HomeSearchPage> {
  final _controller = TextEditingController();
  bool _loading = false;
  String? _error;
  List<Book> _results = [];

  Future<void> _doSearch() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _results = [];
    });
    try {
      final res = await BookApi.search(q);
      setState(() => _results = res);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buscar libros')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        labelText: 'Buscar por título, autor…',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _doSearch(),
                      textInputAction: TextInputAction.search,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _doSearch,
                    icon: const Icon(Icons.search),
                    label: const Text('Buscar'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: _results.isEmpty
                    ? const Center(child: Text('Introduce un término y pulsa Buscar'))
                    : ListView.separated(
                        itemCount: _results.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final b = _results[i];
                          return ListTile(
                            leading: _BookThumb(url: b.thumbnail),
                            title: Text(b.title),
                            subtitle: Text(b.authors),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => DetailsPage(book: b)),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookThumb extends StatelessWidget {
  const _BookThumb({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final has = url.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: has
          ? Image.network(url, width: 48, height: 64, fit: BoxFit.cover)
          : Container(
              width: 48,
              height: 64,
              color: Colors.grey.shade300,
              child: const Icon(Icons.menu_book),
            ),
    );
  }
}

// === UI: DETAILS ===
class DetailsPage extends StatefulWidget {
  const DetailsPage({super.key, required this.book});
  final Book book;

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage> {
  bool _fav = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final exists = await FavoritesDb.instance.exists(widget.book.id);
    if (mounted) setState(() => _fav = exists);
  }

  Future<void> _toggle() async {
    if (_fav) {
      await FavoritesDb.instance.remove(widget.book.id);
      if (mounted) setState(() => _fav = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Eliminado de Favoritos')),
        );
      }
    } else {
      await FavoritesDb.instance.add(widget.book);
      if (mounted) setState(() => _fav = true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Añadido a Favoritos')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.book;
    return Scaffold(
      appBar: AppBar(title: const Text('Detalles del libro')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _toggle,
        icon: Icon(_fav ? Icons.favorite : Icons.favorite_border),
        label: Text(_fav ? 'Quitar de Favoritos' : 'Añadir a Favoritos'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BookThumb(url: b.thumbnail),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(b.title, style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        Text(b.authors, style: Theme.of(context).textTheme.bodyMedium),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Icon(Icons.event, size: 18),
                            const SizedBox(width: 4),
                            Text('Publicado: ${b.publishedDate}'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Descripción', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(b.description),
              const SizedBox(height: 80), // space for FAB
            ],
          ),
        ),
      ),
    );
  }
}

// === UI: FAVORITES ===
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  List<Book> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final all = await FavoritesDb.instance.all();
    if (mounted) setState(() {
      _items = all;
      _loading = false;
    });
  }

  Future<void> _remove(Book b) async {
    await FavoritesDb.instance.remove(b.id);
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Eliminado "${b.title}"')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Favoritos'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(child: Text('No hay favoritos aún'))
              : ListView.separated(
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final b = _items[i];
                    return Dismissible(
                      key: ValueKey(b.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Colors.red,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: const Icon(Icons.delete, color: Colors.white),
                      ),
                      onDismissed: (_) => _remove(b),
                      child: ListTile(
                        leading: _BookThumb(url: b.thumbnail),
                        title: Text(b.title),
                        subtitle: Text(b.authors),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DetailsPage(book: b)),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
