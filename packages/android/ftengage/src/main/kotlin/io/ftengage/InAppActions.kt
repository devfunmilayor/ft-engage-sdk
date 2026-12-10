package io.ftengage

/** What the SDK can do for an action on its own, so the message code and the tests share one place for the rules. */
internal class ActionHost(
    val handler: ((EngageAction) -> Boolean)?,
    val open: (String) -> Unit,
    val page: (Int) -> Unit,
    val copy: (String) -> Unit,
    val track: (String) -> Unit,
    val pushPermission: () -> Unit,
)

internal enum class Outcome { STAY, CLOSE }

/** A button that only closes is a dismissal; anything else counts as a tap. */
internal fun dismissOnly(actions: List<EngageAction>) = actions.isNotEmpty() && actions.all { it is EngageAction.Close }

/** The plain (version 1) card's button, as an action, so old messages reach `onAction` too. */
internal fun plainActions(url: String?): List<EngageAction> = url?.let { listOf(EngageAction.DeepLink(it)).filter { a -> EngageAction.openable(a.url) } } ?: emptyList()

/**
 * Runs actions in order. The app's handler sees each one first; when it does not handle it, the SDK does: links open
 * in the browser or the app that owns them, close, page, copy, track and the notification permission are done here,
 * and opening a screen or the chat is left to the app. The message closes after a close or after leaving for somewhere.
 */
internal fun runActions(actions: List<EngageAction>, host: ActionHost): Outcome {
    var outcome = Outcome.STAY
    for (a in actions) {
        val handled = runCatching { host.handler?.invoke(a) == true }.getOrDefault(false)
        when (a) {
            is EngageAction.OpenUrl -> { if (!handled && EngageAction.openable(a.url)) host.open(a.url); outcome = Outcome.CLOSE }
            is EngageAction.DeepLink -> { if (!handled && EngageAction.openable(a.url)) host.open(a.url); outcome = Outcome.CLOSE }
            is EngageAction.OpenScreen, EngageAction.OpenChat -> outcome = Outcome.CLOSE
            EngageAction.Close -> outcome = Outcome.CLOSE
            is EngageAction.Page -> if (!handled) host.page(a.page)
            is EngageAction.Copy -> if (!handled) host.copy(a.value)
            is EngageAction.Track -> if (!handled) host.track(a.event)
            EngageAction.PushPermission -> if (!handled) host.pushPermission()
        }
    }
    return outcome
}

private val EngageAction.url: String get() = when (this) { is EngageAction.OpenUrl -> url; is EngageAction.DeepLink -> url; else -> "" }

/** A screen of the app a message can open: a route (`/cards`, `/transfer/:id`) and the name people will recognise. */
data class EngageScreen(val route: String, val name: String) {
    internal fun valid() = Regex("^/[A-Za-z0-9/_:.-]{0,199}$").matches(route) && name.trim().length in 1..80
}
