// Enforce a single HTTPS URL for public documents. Other assets stay on the CDN.
export default {
  fetch(request, env) {
    const url = new URL(request.url)
    if (url.protocol === 'http:' && url.hostname === 'openskydive.opendevsociety.org') {
      url.protocol = 'https:'
      return Response.redirect(url, 308)
    }
    return env.ASSETS.fetch(request)
  },
}
