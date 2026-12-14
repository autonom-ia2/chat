import { INSTALLATION_TYPES } from 'dashboard/constants/installationTypes';
import {
  CALL_LISTEN_PERMISSION,
  CONVERSATION_PERMISSIONS,
  ROLES,
} from 'dashboard/constants/permissions';
import { frontendURL } from '../../../helper/URLHelper';
const CallsIndex = () => import('./pages/CallsIndex.vue');

export const routes = [
  {
    path: frontendURL('accounts/:accountId/calls'),
    name: 'calls_dashboard_index',
    component: CallsIndex,
    meta: {
      // #3890: quem só tem "Ouvir ligações ao vivo" na função também entra, para ouvir pela faixa "Em ligação agora".
      permissions: [
        ...ROLES,
        ...CONVERSATION_PERMISSIONS,
        CALL_LISTEN_PERMISSION,
      ],
      installationTypes: [
        INSTALLATION_TYPES.CLOUD,
        INSTALLATION_TYPES.ENTERPRISE,
      ],
    },
  },
];
