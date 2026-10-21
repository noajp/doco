//======================================================================
// MARK: - TripsListView.swift
// Purpose: Your group trips — ongoing, upcoming and past — and the way in
//          to create one
// Path: DoCo/Views/Trips/TripsListView.swift
//======================================================================

import SwiftUI

//###########################################################################
// MARK: - Trips Entry Row
// Function: TripsEntryRow
// Overview: Own-profile entry point, under My Map
//###########################################################################

struct TripsEntryRow: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "person.3.fill")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(0.12)))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Trips")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Put a trip with friends on one map")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

//###########################################################################
// MARK: - Trips List View
// Function: TripsListView
// Overview: Lists the trips you are a member of; + creates one
//###########################################################################

struct TripsListView: View {
    @State private var trips: [Trip] = []
    @State private var isLoading = true
    @State private var showingCreate = false
    @State private var loadFailed = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed && trips.isEmpty {
                VStack(spacing: 12) {
                    Text("Couldn't load your trips.")
                        .foregroundColor(.white.opacity(0.8))
                    Button("Try again") { Task { await reload() } }
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if trips.isEmpty {
                emptyState
            } else {
                List {
                    section("Now", trips.filter(\.isOngoing))
                    section("Upcoming", trips.filter { !$0.isOngoing && !$0.isOver })
                    section("Memories", trips.filter(\.isOver))
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .background(MinimalDesign.Colors.background.ignoresSafeArea())
        .navigationTitle("Trips")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingCreate = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                }
                .accessibilityLabel("New trip")
            }
        }
        .sheet(isPresented: $showingCreate) {
            CreateTripView { created in
                trips.insert(created, at: 0)
            }
        }
        .navigationDestination(for: Trip.self) { trip in
            TripMapView(trip: trip) { removed in
                trips.removeAll { $0.id == removed.id }
            }
        }
        .task { await reload() }
        .refreshable { await reload() }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Trip]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { trip in
                    NavigationLink(value: trip) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(trip.name)
                                .font(.system(size: 16, weight: .semibold))
                            Text(TripDates.text(trip))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "map")
                .font(.system(size: 40))
                .foregroundColor(.white.opacity(0.5))
            Text("No trips yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.white)
            Text("Make a trip, add friends you follow each other with, and everyone's posts from it land on one map that stays after the trip.")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button { showingCreate = true } label: {
                Text("Create a trip")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(Color.white, in: Capsule())
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func reload() async {
        do {
            trips = try await TripService.shared.fetchTrips()
            loadFailed = false
        } catch {
            SecureLogger.shared.error("TripsListView.reload: \(error.localizedDescription)")
            loadFailed = true
        }
        isLoading = false
    }
}

//###########################################################################
// MARK: - Trip Dates
//###########################################################################

enum TripDates {
    static func text(_ trip: Trip) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        let start = f.string(from: trip.startsOn), end = f.string(from: trip.endsOn)
        return start == end ? start : "\(start) – \(end)"
    }
}
