package io.ftengage.chat

import io.ftengage.chat.ui.chatDocumentMime
import org.junit.Test
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull

class ChatDocumentsTest {
    private val docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    @Test
    fun `documents the chat accepts are recognised by type or by name and nothing else is`() {
        assertEquals(docx, chatDocumentMime("contract.docx"))
        assertEquals(docx, chatDocumentMime("CONTRACT.DOCX", "application/octet-stream"))
        assertEquals(docx, chatDocumentMime("x", docx))
        assertEquals("text/csv", chatDocumentMime("data.csv", "application/vnd.ms-excel"))
        for (bad in listOf("setup.exe", "archive.zip", "page.html", "logo.svg", "noextension")) assertNull(bad, chatDocumentMime(bad))
    }
}
