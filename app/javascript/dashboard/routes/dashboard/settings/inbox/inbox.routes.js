import { FEATURE_FLAGS } from '../../../../featureFlags';
import { frontendURL } from '../../../../helper/URLHelper';
import { INBOX_PERMISSIONS } from 'dashboard/constants/permissions.js';
import store from 'dashboard/store';
import { ROTAS, ehRotaDaJornada } from './canais/conectar/jornada';

const ChannelFactory = () => import('./ChannelFactory.vue');
const SettingsContent = () => import('../Wrapper.vue');
const SettingsWrapper = () => import('../SettingsWrapper.vue');
// #3614: a porta escolhe a lista nova (flag canais_de_atendimento) ou a de sempre.
const InboxHome = () => import('./canais/CanaisDeAtendimentoPorta.vue');
const Settings = () => import('./Settings.vue');
const InboxChannel = () => import('./InboxChannels.vue');
// #3649: a porta escolhe a escolha nova do canal (flag adicionar_canal_novo) ou a grade de sempre.
const ChannelList = () => import('./canais/adicionar/EscolhaDoCanalPorta.vue');
const AddAgents = () => import('./AddAgents.vue');
const FinishSetup = () => import('./FinishSetup.vue');
// #3651: a jornada de conectar o WhatsApp do celular (flag conectar_whatsapp_novo): QR Code, quem atende e pronto.
const ConectarPeloQr = () => import('./canais/conectar/ConectarPeloQr.vue');
const QuemAtende = () => import('./canais/conectar/QuemAtende.vue');
const CanalPronto = () => import('./canais/conectar/CanalPronto.vue');

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/inboxes'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          redirect: to => {
            return { name: 'settings_inbox_list', params: to.params };
          },
        },
        {
          path: 'list',
          name: 'settings_inbox_list',
          component: InboxHome,
          meta: {
            featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
            permissions: ['administrator', ...INBOX_PERMISSIONS],
          },
        },
      ],
    },
    {
      path: frontendURL('accounts/:accountId/settings/inboxes'),
      component: SettingsContent,
      props: params => {
        // #3649: a escolha nova do canal traz o próprio topo (o herói e o "voltar"); sem o cabeçalho "Caixas de Entrada".
        // Lido na renderização, acompanha a conta quando ela chega depois do F5.
        const ligada = flag =>
          store.getters['accounts/isFeatureEnabledonAccount'](
            Number(params.params.accountId),
            flag
          );
        // #3651: as telas de conectar o WhatsApp do celular também trazem o próprio topo.
        if (
          (params.name === 'settings_inbox_new' &&
            ligada(FEATURE_FLAGS.ADICIONAR_CANAL_NOVO)) ||
          (ehRotaDaJornada(params) &&
            ligada(FEATURE_FLAGS.CONECTAR_WHATSAPP_NOVO))
        ) {
          return { headerTitle: '', icon: '', showBackButton: false };
        }
        // #3669: a tela do canal no desenho novo traz o próprio topo, com o "voltar" para a lista de canais.
        if (
          params.name === 'settings_inbox_show' &&
          ligada(FEATURE_FLAGS.CANAL_CONECTADO_NOVO)
        ) {
          return {
            headerTitle: '',
            icon: '',
            showBackButton: false,
            fullWidth: true,
          };
        }
        const showBackButton = params.name !== 'settings_inbox_list';
        const fullWidth = params.name === 'settings_inbox_show';
        return {
          headerTitle: 'INBOX_MGMT.HEADER',
          icon: 'mail-inbox-all',
          showBackButton,
          fullWidth,
        };
      },
      children: [
        {
          path: 'new',
          component: InboxChannel,
          children: [
            {
              path: '',
              name: 'settings_inbox_new',
              component: ChannelList,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
            },
            {
              path: ':inbox_id/finish',
              name: 'settings_inbox_finish',
              component: FinishSetup,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
            },
            {
              path: ':inbox_id/conectar',
              name: ROTAS.CONECTAR,
              component: ConectarPeloQr,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
            },
            {
              path: ':inbox_id/quem-atende',
              name: ROTAS.QUEM,
              component: QuemAtende,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
            },
            {
              path: ':inbox_id/pronto',
              name: ROTAS.PRONTO,
              component: CanalPronto,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
            },
            {
              path: ':sub_page',
              name: 'settings_inboxes_page_channel',
              component: ChannelFactory,
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
              props: route => {
                return { channelName: route.params.sub_page };
              },
            },
            {
              path: ':inbox_id/agents',
              name: 'settings_inboxes_add_agents',
              meta: {
                featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
                permissions: ['administrator', 'inbox_manage'],
              },
              component: AddAgents,
            },
          ],
        },
        {
          path: ':inboxId/:tab?',
          name: 'settings_inbox_show',
          component: Settings,
          meta: {
            featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
            permissions: ['administrator', ...INBOX_PERMISSIONS],
          },
        },
      ],
    },
  ],
};
