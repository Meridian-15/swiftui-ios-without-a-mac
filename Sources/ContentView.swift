import SwiftUI

struct ContentView: View {
    @State private var counter = TapCounter()

    var body: some View {
        VStack(spacing: 16) {
            Text("Hello from Windows")
                .font(.title2.bold())
                .accessibilityIdentifier("greetingTitle")
            Button(counter.buttonTitle) {
                counter.increment()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("tapButton")
        }
        .padding()
    }
}
