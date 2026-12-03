import AcceptInvitation from './Index.vue';

// The dashboard serves this page; the login app has the same route. Both use this one.
export default {
  path: '/accept-invitation',
  name: 'accept_invitation',
  component: AcceptInvitation,
  meta: { ignoreSession: true },
  props: route => ({
    token: route.query.token,
    // Comes in the link of the invitation e-mail, after the "#", so it never reaches a server.
    invitationProof: new URLSearchParams(route.hash.slice(1)).get(
      'email_proof'
    ),
  }),
};
