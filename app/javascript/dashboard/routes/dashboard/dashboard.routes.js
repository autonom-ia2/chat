import { routes as relationshipRoutes } from './relationships/routes';
import { routes as relacionamentosRoutes } from './relacionamentos/relacionamentos.routes';
import settings from './settings/settings.routes';
import conversation from './conversation/conversation.routes';
import { routes as searchRoutes } from '../../modules/search/search.routes';
import { routes as callRoutes } from './calls/routes';
import { routes as contactRoutes } from './contacts/routes';
import { routes as crmRoutes } from './crm/crm.routes';
import { routes as financialRoutes } from './financial/financial.routes';
import { routes as seusPostsRoutes } from './seusPosts/seusPosts.routes';
import { routes as fidelidadeRoutes } from './fidelidade/fidelidade.routes';
import { routes as autonomiaRoutes } from './autonomia/autonomia.routes';
import { routes as automacoesRoutes } from './automacoes/automacoes.routes';
import { routes as modelosWhatsappRoutes } from './campaigns/modelos/modelos.routes';
import { routes as companyRoutes } from './companies/routes';
import { routes as inboxRoutes } from './inbox/routes';
import { routes as firstStepsRoutes } from './onboarding/firstSteps.routes';
import { routes as centralDeAjudaRoutes } from './centralDeAjuda/centralDeAjuda.routes';
import { frontendURL } from '../../helper/URLHelper';
import helpcenterRoutes from './helpcenter/helpcenter.routes';
import campaignsRoutes from './campaigns/campaigns.routes';
import { withCampaignJourneyRedirects } from './campaigns/journey/journeyRedirects';
import { routes as captainRoutes } from './captain/captain.routes';
import { routes as copilotRoutes } from './copilot/routes';
import AppContainer from './Dashboard.vue';
import Suspended from './suspended/Index.vue';
import NoAccounts from './noAccounts/Index.vue';
import ShopifySelectAccount from './shopify/SelectAccount.vue';
import OnboardingAccountDetails from './onboarding/Index.vue';
import OnboardingInboxSetup from './onboarding/InboxSetup.vue';
import OauthAuthorize from './oauth/Authorize.vue';

export default {
  routes: [
    {
      path: frontendURL('shopify/select-account'),
      name: 'shopify_select_account',
      component: ShopifySelectAccount,
    },
    {
      path: frontendURL('accounts/:accountId'),
      component: AppContainer,
      children: [
        ...relationshipRoutes,
        ...relacionamentosRoutes,
        ...captainRoutes,
        ...copilotRoutes,
        ...inboxRoutes,
        ...conversation.routes,
        ...settings.routes,
        ...callRoutes,
        ...withCampaignJourneyRedirects(contactRoutes),
        ...crmRoutes,
        ...financialRoutes,
        ...seusPostsRoutes,
        ...fidelidadeRoutes,
        ...autonomiaRoutes,
        ...automacoesRoutes,
        ...modelosWhatsappRoutes,
        ...companyRoutes,
        ...searchRoutes,
        ...helpcenterRoutes.routes,
        ...withCampaignJourneyRedirects(campaignsRoutes.routes),
        ...firstStepsRoutes,
        ...centralDeAjudaRoutes,
      ],
    },
    {
      path: frontendURL('accounts/:accountId/onboarding'),
      name: 'onboarding_account_details',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: OnboardingAccountDetails,
    },
    {
      path: frontendURL('accounts/:accountId/onboarding/inbox-setup'),
      name: 'onboarding_inbox_setup',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: OnboardingInboxSetup,
    },
    {
      path: frontendURL('accounts/:accountId/suspended'),
      name: 'account_suspended',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: Suspended,
    },
    {
      path: frontendURL('accounts/:accountId/oauth/authorize'),
      name: 'oauth_authorize',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: OauthAuthorize,
    },
    {
      // OAuth clients open this URL without an account; the router guard moves them into the current one
      path: frontendURL('oauth/authorize'),
      name: 'oauth_authorize_link',
      component: { render: () => null },
    },
    {
      path: frontendURL('no-accounts'),
      name: 'no_accounts',
      component: NoAccounts,
    },
    {
      // Install links from the tools catalog can't know the account; the router guard moves them into the current one
      path: frontendURL('captain/toolsets/install'),
      name: 'captain_toolset_install_link',
      component: { render: () => null },
    },
  ],
};
