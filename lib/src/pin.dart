String _str(Object? v) => v is String ? v : '';

/// Research kept with a scene or story entry, with a link to where it came from.
class Pin {
  Pin({this.title = '', this.from = '', this.text = '', this.link = ''});
  final String title, from, text, link;

  factory Pin.fromJson(Map<String, dynamic> j) => Pin(
      title: _str(j['title']),
      from: _str(j['from']),
      text: _str(j['text']),
      link: _str(j['link']));
  Map<String, dynamic> toJson() =>
      {'title': title, 'from': from, 'text': text, 'link': link};
}
