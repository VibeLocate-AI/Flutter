class ReviewResultModel {
  const ReviewResultModel({
    required this.propertyId,
    required this.rating,
    required this.totalReviews,
    required this.message,
    this.reviewId,
  });

  final int propertyId;
  final int? reviewId;
  final double rating;
  final int totalReviews;
  final String message;

  factory ReviewResultModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return ReviewResultModel(
      reviewId: int.tryParse(json['review_id']?.toString() ?? ''),
      propertyId: int.tryParse(
            json['property_id']?.toString() ?? '',
          ) ??
          0,
      rating: double.tryParse(
            json['rating']?.toString() ?? '',
          ) ??
          0,
      totalReviews: int.tryParse(
            json['total_reviews']?.toString() ?? '',
          ) ??
          0,
      message:
          json['message']?.toString() ?? '',
    );
  }
}
