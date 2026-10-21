//======================================================================
// MARK: - CreateTripView.swift
// Purpose: Name a trip, pick its days and the friends who come along
// Path: DoCo/Views/Trips/CreateTripView.swift
//======================================================================

import SwiftUI

//###########################################################################
// MARK: - Create Trip View
// Function: CreateTripView
// Overview: Only mutual follows can be added (the database enforces the
//           same rule). Joining by invite link comes with ELE_DGR-002.
//###########################################################################

struct CreateTripView: View {
    let onCreated: (Trip) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var startsOn = Calendar.current.startOfDay(for: Date())
    @State private var endsOn = Calendar.current.startOfDay(for: Date())
    @State private var friends: [UserProfile] = []
    @State private var selected: Set<String> = []
    @State private var loadingFriends = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var maxEnd: Date {
        Calendar.current.date(byAdding: .day, value: TripService.maxDays, to: startsOn) ?? startsOn
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Trip name (e.g. Kyoto weekend)", text: $name)
                        .onChange(of: name) { _, new in
                            if new.count > TripService.maxNameLength { name = String(new.prefix(TripService.maxNameLength)) }
                        }
                }

                Section("Days") {
                    DatePicker("Starts", selection: $startsOn, displayedComponents: .date)
                        .onChange(of: startsOn) { _, new in
                            if endsOn < new { endsOn = new }
                            if endsOn > maxEnd { endsOn = maxEnd }
                        }
                    DatePicker("Ends", selection: $endsOn, in: startsOn...maxEnd, displayedComponents: .date)
                }

                Section {
                    if loadingFriends {
                        ProgressView()
                    } else if friends.isEmpty {
                        Text("You can add people you follow who also follow you. You can still make a trip on your own.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(friends) { friend in
                            Button {
                                toggle(friend.id.lowercased())
                            } label: {
                                HStack {
                                    Text(friend.displayName ?? friend.userid ?? "Friend")
                                        .foregroundColor(.primary)
                                    Spacer()
                                    if selected.contains(friend.id.lowercased()) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(MinimalDesign.Colors.accentRed)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("Who's coming")
                } footer: {
                    Text("Members see every post attached to the trip, even after it leaves the public map.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundColor(.red).font(.system(size: 13))
                    }
                }
            }
            .navigationTitle("New Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await save() } }
                            .fontWeight(.semibold)
                            .disabled(!canSave)
                    }
                }
            }
            .task {
                friends = await TripService.shared.fetchMutualFollows()
                loadingFriends = false
            }
        }
        .preferredColorScheme(.dark)
    }

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let trip = try await TripService.shared.createTrip(
                name: name, startsOn: startsOn, endsOn: endsOn, memberIds: Array(selected)
            )
            onCreated(trip)
            dismiss()
        } catch let error as TripService.TripError {
            errorMessage = error.localizedDescription
        } catch {
            SecureLogger.shared.error("CreateTripView.save: \(error.localizedDescription)")
            errorMessage = "Couldn't create the trip. Please try again."
        }
    }
}
