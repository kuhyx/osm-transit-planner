import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/links.dart';
import 'package:osm_transit_planner/ui/nearby_panel.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';

/// Shows all that is known of [spot] and asks what to do with it.
Future<PlaceAction?> askSpot(
  BuildContext context,
  Planner planner,
  Spot spot,
) => askAction(
  context,
  const [PlaceAction.to, PlaceAction.from, PlaceAction.share, PlaceAction.save],
  // The reviews may come later than the sheet.
  about: ListenableBuilder(
    listenable: planner.nearby!,
    builder: (_, _) => _About(planner: planner, spot: spot),
  ),
  below: ListenableBuilder(
    listenable: planner.nearby!,
    builder: (_, _) => _Reviews(nearby: planner.nearby!, spot: spot),
  ),
);

class _About extends StatelessWidget {
  const new({required this.planner, required this.spot});

  final Planner planner;
  final Spot spot;

  @override
  Widget build(BuildContext context) {
    // Some have several numbers.
    final phone = spot.phone?.split(';').first.trim();
    final website = spot.website;
    return Column(
      children: [
        ListTile(
          title: Text(spot.place.name),
          subtitle: SpotFacts(planner: planner, spot: spot),
        ),
        if (spot.hours case final hours?)
          ListTile(
            leading: const Icon(Icons.schedule),
            title: Text(S.of(context).hours(hours)),
          ),
        if (phone != null)
          ListTile(
            leading: const Icon(Icons.phone_outlined),
            title: Text(phone),
            onTap: () => unawaited(
              openPage(
                context,
                Uri(
                  scheme: 'tel',
                  path: phone.replaceAll(RegExp('[^+0-9]'), ''),
                ),
              ),
            ),
          ),
        if (website != null)
          ListTile(
            leading: const Icon(Icons.public),
            title: Text(website.host),
            onTap: () => unawaited(openPage(context, website)),
          ),
      ],
    );
  }
}

class _Reviews extends StatelessWidget {
  const new({required this.nearby, required this.spot});

  final NearbySearch nearby;
  final Spot spot;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final reviews = nearby.reviewsOf(spot);
    final place = spot.place;
    return Column(
      children: [
        const Divider(),
        ListTile(
          title: Text(
            s.reviews,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (nearby.reviewsFailed)
          ListTile(
            leading: const Icon(Icons.cloud_off),
            title: Text('${s.reviewsFailed}: ${nearby.reviewsCause}'),
          )
        else if (reviews == null)
          const LinearProgressIndicator()
        else if (reviews.isEmpty)
          ListTile(title: Text(s.noReviews))
        else
          ...reviews.map(_ReviewTile.new),
        ListTile(
          leading: const Icon(Icons.open_in_new),
          title: Text(s.googleReviews),
          onTap: () => unawaited(
            openPage(
              context,
              googleReviews(place.name, place.area, place.position),
            ),
          ),
        ),
        AppTap(
          onTap: () => unawaited(
            openPage(context, Uri.parse('https://mangrove.reviews')),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              s.reviewSource,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const new(this.review);

  final Review review;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final about = [
      if (review.author.isNotEmpty) review.author,
      s.date(review.written),
    ].join(' · ');
    return ListTile(
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xs,
        children: [
          const Icon(Icons.star, size: 16),
          Flexible(child: Text(s.stars(review.rating))),
        ],
      ),
      title: Text(review.text.isEmpty ? about : review.text),
      subtitle: review.text.isEmpty ? null : Text(about),
    );
  }
}
