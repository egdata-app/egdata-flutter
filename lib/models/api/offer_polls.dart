/// Poll summary data for an offer from `GET /v1/offers/{id}/polls`.
class OfferPolls {
  final String? id;
  final Map<String, dynamic>? data;

  OfferPolls({this.id, this.data});

  factory OfferPolls.fromJson(Map<String, dynamic> json) {
    final pollMap = json['poll'] is Map<String, dynamic>
        ? json['poll'] as Map<String, dynamic>
        : json;
    return OfferPolls(
      id: (pollMap['_id'] as String?) ?? (pollMap['id'] as String?),
      data: pollMap,
    );
  }

  Map<String, dynamic> toJson() {
    return data ?? {};
  }
}
