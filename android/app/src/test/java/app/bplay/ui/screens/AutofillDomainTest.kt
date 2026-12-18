package app.bplay.ui.screens

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AutofillDomainTest {
    @Test
    fun hostAndSchemeBecomeHttpUri() {
        assertEquals("http://192.168.0.30", autofillWebDomain("192.168.0.30", "smb"))
        assertEquals("http://github.com", autofillWebDomain("GitHub.COM", "smb"))
        assertEquals("http://nas.local", autofillWebDomain("nas.local", "http"))
    }

    @Test
    fun tlsSchemesUseHttps() {
        assertEquals("https://dav.example.com", autofillWebDomain("dav.example.com", "https"))
        assertEquals("https://dav.example.com", autofillWebDomain("https://dav.example.com/path", "smb"))
        assertEquals("https://ftp.example.com", autofillWebDomain("ftp.example.com", "ftps"))
    }

    @Test
    fun pastedUrlPortAndIpv6AreNormalized() {
        assertEquals("http://192.168.0.30", autofillWebDomain("192.168.0.30:1445", "smb"))
        assertEquals("http://example.com", autofillWebDomain("smb://user@example.com/share", "smb"))
        assertEquals("http://[fe80::1]", autofillWebDomain("fe80::1", "smb"))
    }

    @Test
    fun blankOrWhitespaceHostIsNotExposed() {
        assertNull(autofillWebDomain("", "smb"))
        assertNull(autofillWebDomain("   ", "smb"))
        assertNull(autofillWebDomain("bad host", "smb"))
    }
}
