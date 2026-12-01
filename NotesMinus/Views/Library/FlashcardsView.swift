import SwiftUI

struct FlashcardsLibraryView: View {
    @EnvironmentObject private var store: LibraryStore

    @State private var showingNewDeckAlert = false
    @State private var newDeckTitle = ""

    var body: some View {
        Group {
            if store.flashcardDecks.isEmpty {
                ContentUnavailableView {
                    Label("No Flashcard Decks", systemImage: "rectangle.on.rectangle.angled")
                } description: {
                    Text("Create study decks with front & back cards, star tough cards, and quiz yourself offline.")
                } actions: {
                    Button("New Deck") {
                        newDeckTitle = ""
                        showingNewDeckAlert = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(store.flashcardDecks) { deck in
                        NavigationLink {
                            FlashcardDeckDetailView(deckID: deck.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(deck.title)
                                        .font(.headline)
                                    Text("\(deck.cards.count) \(deck.cards.count == 1 ? "card" : "cards")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                let starred = deck.cards.filter(\.isStarred).count
                                if starred > 0 {
                                    Label("\(starred)", systemImage: "star.fill")
                                        .font(.caption)
                                        .foregroundStyle(.yellow)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteDeck(id: store.flashcardDecks[idx].id)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newDeckTitle = ""
                    showingNewDeckAlert = true
                } label: {
                    Label("New Deck", systemImage: "plus")
                }
            }
        }
        .alert("New Flashcard Deck", isPresented: $showingNewDeckAlert) {
            TextField("Deck Title", text: $newDeckTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                store.createDeck(title: newDeckTitle)
            }
        }
    }
}

struct FlashcardDeckDetailView: View {
    let deckID: UUID
    @EnvironmentObject private var store: LibraryStore

    @State private var showingAddCard = false
    @State private var editingCard: FlashcardItem?
    @State private var newFront = ""
    @State private var newBack = ""
    @State private var isStudying = false
    @State private var studyStarredOnly = false

    private var deck: FlashcardDeck? {
        store.flashcardDecks.first { $0.id == deckID }
    }

    var body: some View {
        Group {
            if let deck {
                List {
                    if !deck.cards.isEmpty {
                        Section {
                            Button {
                                studyStarredOnly = false
                                isStudying = true
                            } label: {
                                Label("Study All Cards (\(deck.cards.count))", systemImage: "play.circle.fill")
                                    .font(.headline)
                            }

                            let starredCount = deck.cards.filter(\.isStarred).count
                            if starredCount > 0 {
                                Button {
                                    studyStarredOnly = true
                                    isStudying = true
                                } label: {
                                    Label("Study Starred Cards (\(starredCount))", systemImage: "star.circle.fill")
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }

                    Section("Cards") {
                        ForEach(deck.cards) { card in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(card.front)
                                        .font(.subheadline.weight(.semibold))
                                    Text(card.back)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    toggleStar(cardID: card.id)
                                } label: {
                                    Image(systemName: card.isStarred ? "star.fill" : "star")
                                        .foregroundStyle(card.isStarred ? .yellow : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingCard = card
                                newFront = card.front
                                newBack = card.back
                                showingAddCard = true
                            }
                        }
                        .onDelete { offsets in
                            var updated = deck
                            updated.cards.remove(atOffsets: offsets)
                            store.updateDeck(updated)
                        }
                    }
                }
                .navigationTitle(deck.title)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            editingCard = nil
                            newFront = ""
                            newBack = ""
                            showingAddCard = true
                        } label: {
                            Label("Add Card", systemImage: "plus")
                        }
                    }
                }
                .sheet(isPresented: $showingAddCard) {
                    NavigationStack {
                        Form {
                            Section("Front (Question)") {
                                TextEditor(text: $newFront)
                                    .frame(minHeight: 90)
                            }
                            Section("Back (Answer)") {
                                TextEditor(text: $newBack)
                                    .frame(minHeight: 110)
                            }
                        }
                        .navigationTitle(editingCard == nil ? "New Flashcard" : "Edit Flashcard")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { showingAddCard = false }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button(editingCard == nil ? "Add" : "Save") {
                                    var updated = deck
                                    let f = newFront.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let b = newBack.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if let existing = editingCard,
                                       let idx = updated.cards.firstIndex(where: { $0.id == existing.id }) {
                                        updated.cards[idx].front = f
                                        updated.cards[idx].back = b
                                    } else {
                                        updated.cards.append(FlashcardItem(front: f, back: b))
                                    }
                                    store.updateDeck(updated)
                                    editingCard = nil
                                    showingAddCard = false
                                }
                                .disabled(newFront.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newBack.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                    }
                }
                .fullScreenCover(isPresented: $isStudying) {
                    let cards = studyStarredOnly ? deck.cards.filter(\.isStarred) : deck.cards
                    FlashcardStudyView(deckTitle: deck.title, cards: cards)
                }
            }
        }
    }

    private func toggleStar(cardID: UUID) {
        guard var updated = deck,
              let idx = updated.cards.firstIndex(where: { $0.id == cardID }) else { return }
        updated.cards[idx].isStarred.toggle()
        store.updateDeck(updated)
    }
}

private struct FlashcardStudyView: View {
    let deckTitle: String
    @State var cards: [FlashcardItem]

    @State private var index = 0
    @State private var isFlipped = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if cards.isEmpty {
                    Text("No cards to study.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(index + 1) of \(cards.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    let card = cards[index]
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(.secondarySystemBackground))
                            .shadow(color: .black.opacity(0.1), radius: 12, y: 4)

                        VStack(spacing: 12) {
                            Text(isFlipped ? "ANSWER" : "QUESTION")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                            Text(isFlipped ? card.back : card.front)
                                .font(.title2.weight(.medium))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                        .padding()
                    }
                    .frame(maxWidth: 560, maxHeight: 360)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            isFlipped.toggle()
                        }
                    }

                    Text("Tap card to flip")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 28) {
                        Button {
                            if index > 0 {
                                index -= 1
                                isFlipped = false
                            }
                        } label: {
                            Label("Previous", systemImage: "chevron.left.circle.fill")
                                .font(.title3)
                        }
                        .disabled(index == 0)

                        Button {
                            cards.shuffle()
                            index = 0
                            isFlipped = false
                        } label: {
                            Label("Shuffle", systemImage: "shuffle.circle")
                                .font(.title3)
                        }

                        Button {
                            if index < cards.count - 1 {
                                index += 1
                                isFlipped = false
                            }
                        } label: {
                            Label("Next", systemImage: "chevron.right.circle.fill")
                                .font(.title3)
                        }
                        .disabled(index >= cards.count - 1)
                    }
                }
            }
            .padding()
            .navigationTitle(deckTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
