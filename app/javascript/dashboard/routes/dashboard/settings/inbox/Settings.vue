<script>
import { computed } from 'vue';
import { mapGetters } from 'vuex';
import { shouldBeUrl } from 'shared/helpers/Validators';
import { useAlert } from 'dashboard/composables';
import { useVuelidate } from '@vuelidate/core';
import {
  useCanManage,
  usePermissionGranted,
} from 'dashboard/composables/useCanManage';
import {
  INTEGRATION_MANAGE_PERMISSION,
  TOKEN_MANAGE_PERMISSION,
} from 'dashboard/constants/permissions';
import Avatar from 'next/avatar/Avatar.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import SettingIntroBanner from 'dashboard/components/widgets/SettingIntroBanner.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import SettingsAccordion from 'dashboard/components-next/Settings/SettingsAccordion.vue';
import inboxMixin from 'shared/mixins/inboxMixin';
import FacebookReauthorize from './facebook/Reauthorize.vue';
import InstagramReauthorize from './channels/instagram/Reauthorize.vue';
import TiktokReauthorize from './channels/tiktok/Reauthorize.vue';
import DuplicateInboxBanner from './channels/instagram/DuplicateInboxBanner.vue';
import MicrosoftReauthorize from './channels/microsoft/Reauthorize.vue';
import GoogleReauthorize from './channels/google/Reauthorize.vue';
import WhatsappReauthorize from './channels/whatsapp/Reauthorize.vue';
import WhatsappSwitchAccount from './channels/whatsapp/WhatsappSwitchAccount.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import InboxesAPI from 'dashboard/api/inboxes';
import PreChatFormSettings from './PreChatForm/Settings.vue';
import WeeklyAvailability from './components/WeeklyAvailability.vue';
// #1619: com a flag horario_unico_caixa, o horário do canal do fork no lugar do WeeklyAvailability.
import HorarioDoCanal from './components/HorarioDoCanal.vue';
import GreetingsEditor from 'shared/components/GreetingsEditor.vue';
import ConfigurationPage from './settingsPage/ConfigurationPage.vue';
import ConnectionPage from './settingsPage/ConnectionPage.vue';
import LigacoesDaCaixa from './settingsPage/waha/LigacoesDaCaixa.vue';
import BandwidthConfiguration from './settingsPage/BandwidthConfiguration.vue';
import InboxReconnectionRequired from './components/InboxReconnectionRequired.vue';
import VoiceConfigurationPage from './settingsPage/VoiceConfigurationPage.vue';
import WhatsappCallingPage from './settingsPage/WhatsappCallingPage.vue';
import WhatsappHybridPage from './settingsPage/WhatsappHybridPage.vue';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import CustomerSatisfactionPage from './settingsPage/CustomerSatisfactionPage.vue';
import CollaboratorsPage from './settingsPage/CollaboratorsPage.vue';
import BotConfiguration from './components/BotConfiguration.vue';
// #1648 — com a aba "Agente de IA" por caixa ligada na conta, a aba do robô vira o componente do fork.
import AbaAgenteDeIa from 'dashboard/routes/dashboard/autonomia/agentes/components/AbaAgenteDeIa.vue';
import { agenteIaPorCaixaLigado } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useAgenteIaPorCaixa';
import AccountHealth from './components/AccountHealth.vue';
import TwilioHealth from './components/TwilioHealth.vue';
import WhatsappManualMigrationDialog from './components/WhatsappManualMigrationDialog.vue';
import WhatsappManualMigrationBanner from './components/WhatsappManualMigrationBanner.vue';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import SenderNameExamplePreview from './components/SenderNameExamplePreview.vue';
import LockToSingleConversationPreview from './components/LockToSingleConversationPreview.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SpinnerLoader from 'dashboard/components-next/spinner/Spinner.vue';
import ChannelName from './components/ChannelName.vue';
import TopoDoCanal from './canal/TopoDoCanal.vue';
import CascaDoCanal from './canal/CascaDoCanal.vue';
import VisaoGeral from './canal/VisaoGeral.vue';
import DepoisDe24Horas from './canal/partes/depois24/DepoisDe24Horas.vue';
import { phaseFor, stoppedKeyFor } from './settingsPage/whatsappHybridState';
import QuemAtende from './canal/partes/QuemAtende.vue';
import HorarioEMensagens from './canal/horario/HorarioEMensagens.vue';
import NoSeuSite from './canal/NoSeuSite.vue';
import TrazerConversas from './canal/TrazerConversas.vue';
import { vistoNoSite } from './canal/noSeuSite/codigoDoSite';
import ConexaoDoCelular from './canal/ConexaoDoCelular.vue';
import SaudeDaMeta from './canal/SaudeDaMeta.vue';
import AvisoSoVer from './canal/AvisoSoVer.vue';
import JaEraCanal from './canais/conectar/meta/JaEraCanal.vue';
import { tirarDoEndereco } from './canais/conectar/meta/metaDaJornada';
import CodigoDoChat from './canal/CodigoDoChat.vue';
import MaisAjustes from './canal/MaisAjustes.vue';
import {
  VEREDITOS,
  numeroComProblema,
  vereditoDaMeta,
  webhookComProblema,
} from './canal/saudeDaMeta';
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';
import {
  VISAO_GERAL,
  partesDoCanal,
  parteDoEndereco,
} from './canal/partesDoCanal';
import { ESTADOS, estadoDoCanal } from './canais/estadoDoCanal';
import { avisoDoEmail } from './canal/avisoDoEmail';
import { quemResolve } from './canais/quemResolve';
import { pedeQuemResolve } from './canais/useConsertoDoCanal';
import {
  CANAL_SO_PODE_VER,
  CANAL_QUEM_MUDA,
  CANAL_PEDIDO_AO_ADMIN,
  CANAL_PECA_NA_PARTE,
} from './canal/partes/depois24/soPodeVerOCanal';

// #3669: os estados em que a pessoa resolve algo; levam o ponto vermelho no menu.
// #3669: o endereço que pede para a tela descer até o bloco do código do chat ou das credenciais.
const BLOCO_DA_CONFIGURACAO = '#codigo-do-canal';
// #3669: a parte do celular que responde depois de 24 horas.
const PARTE_24H = 'depois-de-24-horas';
// #4012: a parte das portas de entrada do Instagram.
const PARTE_TRAZER = 'trazer-conversas';
// Onde a Meta mostra a qualidade da conta e pede a revisão de um número limitado.
const GERENCIADOR_DO_WHATSAPP = 'https://business.facebook.com/wa/manage/home/';
const PROBLEMAS_COM_PONTO = [
  ESTADOS.CAIU,
  ESTADOS.NUNCA_CONECTOU,
  ESTADOS.BLOQUEADO,
  ESTADOS.PEDE_LOGIN,
  ESTADOS.OUTRO_NUMERO,
  ESTADOS.EMAIL_PARADO,
  ESTADOS.EMAIL_NAO_SAI,
];
// #3793 PR 7: os campos de "Para quem cuida da tecnologia" a que o cartão do e-mail leva (data-campo-do-aviso).
const CAMPOS_DO_AVISO = ['senha', 'servidor', 'senha_de_envio'];
import { useAgora } from 'dashboard/components-next/conversa-canal/useAgora';
import {
  getInboxIconByType,
  tipoDoIconeDaCaixa,
  getInboxIdentifier,
  INBOX_TYPES,
} from 'dashboard/helper/inbox';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import ColorPicker from 'dashboard/components-next/colorpicker/ColorPicker.vue';
// Escolha única sem <select> nativo (regra do Rodrigo, 18/09/2026; #1487).
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import Widget from 'dashboard/modules/widget-preview/components/Widget.vue';
import AccessToken from 'dashboard/routes/dashboard/settings/profile/AccessToken.vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { META_RESTRICTION_STATUS_URL } from 'dashboard/constants/globals';

export default {
  components: {
    AbaAgenteDeIa,
    Banner,
    BotConfiguration,
    ChannelName,
    CollaboratorsPage,
    ConfigurationPage,
    ConnectionPage,
    LigacoesDaCaixa,
    BandwidthConfiguration,
    InboxReconnectionRequired,
    VoiceConfigurationPage,
    WhatsappCallingPage,
    WhatsappHybridPage,
    CustomerSatisfactionPage,
    FacebookReauthorize,
    GreetingsEditor,
    PreChatFormSettings,
    SettingIntroBanner,
    TopoDoCanal,
    CascaDoCanal,
    VisaoGeral,
    DepoisDe24Horas,
    QuemAtende,
    HorarioEMensagens,
    NoSeuSite,
    TrazerConversas,
    ConexaoDoCelular,
    SaudeDaMeta,
    CodigoDoChat,
    MaisAjustes,
    AvisoSoVer,
    JaEraCanal,
    SettingsToggleSection,
    SettingsFieldSection,
    SettingsAccordion,
    WeeklyAvailability,
    HorarioDoCanal,
    SenderNameExamplePreview,
    LockToSingleConversationPreview,
    MicrosoftReauthorize,
    GoogleReauthorize,
    NextButton,
    SpinnerLoader,
    InstagramReauthorize,
    TiktokReauthorize,
    WhatsappReauthorize,
    WhatsappSwitchAccount,
    DuplicateInboxBanner,
    Editor,
    Avatar,
    ColorPicker,
    ChoiceSelect,
    AccountHealth,
    TwilioHealth,
    WhatsappManualMigrationDialog,
    WhatsappManualMigrationBanner,
    Widget,
    AccessToken,
    Icon,
  },
  mixins: [inboxMixin],
  // #3669: as partes mostram a quem só pode ver o resumo, sem os ajustes travados e sem frases que mandam mudar.
  provide() {
    return {
      [CANAL_SO_PODE_VER]: computed(() => this.soPodeVer),
      [CANAL_QUEM_MUDA]: computed(() => this.quemMuda),
      [CANAL_PEDIDO_AO_ADMIN]: computed(() => this.pedidoAoAdmin),
      [CANAL_PECA_NA_PARTE]: passo => {
        this.pecasNaParte += passo;
      },
    };
  },
  setup() {
    // Trocar a credencial do canal fica com integration_manage; os segredos da plataforma, com token_manage (#2027).
    return {
      // #3669: na tela nova, "Mais ajustes" monta este formulário junto da configuração do canal; as regras dela
      // (chave e segredo do WhatsApp, por exemplo) não podem travar o Atualizar daqui. Na tela antiga, nenhuma aba com
      // formulário próprio fica montada junto deste, então nada muda.
      v$: useVuelidate({ $scope: false }),
      canManage: useCanManage('inbox_manage'),
      canManageIntegrations: usePermissionGranted(
        INTEGRATION_MANAGE_PERMISSION
      ),
      canManageTokens: usePermissionGranted(TOKEN_MANAGE_PERMISSION),
      // #3669: o topo do canal no desenho novo diz quem pode resolver, igual ao cartão da lista de canais.
      podeConectar: usePermissionGranted('inbox_manage'),
      agora: useAgora(),
    };
  },
  data() {
    return {
      // #3911 (S2): a volta do Instagram de um perfil que já era canal daqui. Lido uma vez: o sinal sai do endereço.
      jaEraCanal:
        new URL(window.location.href).searchParams.get('ja_era_canal') === '1',
      // #3763: quantos "Peça a…" a parte aberta mostra (PecaAQuemMuda soma ao montar e tira ao sair).
      pecasNaParte: 0,
      hybridAvailable: false,
      // #3669: o último estado do celular de depois de 24 horas (a consulta da abertura e a parte, quando aberta).
      celular24h: null,
      avatarFile: null,
      avatarUrl: '',
      greetingEnabled: true,
      greetingMessage: '',
      emailCollectEnabled: false,
      senderNameType: 'friendly',
      businessName: '',
      locktoSingleConversation: false,
      allowMessagesAfterResolved: true,
      continuityViaEmail: true,
      selectedInboxName: '',
      channelWebsiteUrl: '',
      webhookUrl: '',
      channelWelcomeTitle: '',
      channelWelcomeTagline: '',
      selectedFeatureFlags: [],
      replyTime: '',
      selectedTabIndex: 0,
      abrindoLogin: false,
      // #3669: o último login da plataforma não deu certo; o cartão do topo diz isso até a próxima tentativa.
      // #3669: o motivo da última falha do login: '' | 'cancelou' | 'conta' | 'recusou' | 'outro'.
      erroDoLogin: '',
      // Quantas vezes seguidas o login falhou: da segunda em diante, o cartão leva à Ajuda.
      falhasDoLogin: 0,
      // #3669: a lista de canais carregou (ou já estava aqui) / a última tentativa de carregar falhou.
      listaCarregada: false,
      listaNaoCarregou: false,
      // #3669: a conexão do celular, na Visão geral, pede algo (QR Code, número certo).
      conexaoComProblema: false,
      // #3669: o celular conectado é de outro número; o topo diz isso no lugar de "Funcionando".
      conexaoOutroNumero: false,
      selectedPortalSlug: '',
      showBusinessNameInput: false,
      healthData: null,
      isLoadingHealth: false,
      healthError: null,
      falhasDaSaude: 0,
      descerAoCarregarASaude: false,
      isRegisteringWebhook: false,
      // Falhas seguidas do "Registrar agora": da segunda em diante, o cartão traz o pedido ao suporte.
      falhasDoRegistro: 0,
      isEnablingCalling: false,
      isTransferringWhatsAppToManual: false,
      widgetBubblePosition: 'right',
      widgetBubbleType: 'standard',
      widgetBubbleLauncherTitle: '',
    };
  },
  computed: {
    ...mapGetters({
      accountId: 'getCurrentAccountId',
      getAccount: 'accounts/getAccount',
      isFeatureEnabledonAccount: 'accounts/isFeatureEnabledonAccount',
      isOnChatwootCloud: 'globalConfig/isOnChatwootCloud',
      isMetaMessageSendingDisabled: 'globalConfig/isMetaMessageSendingDisabled',
      uiFlags: 'inboxes/getUIFlags',
      portals: 'portals/allPortals',
    }),
    // #1648 — aba "Agente de IA" por caixa (piloto); desligada, as abas de sempre.
    agenteIaPorCaixa() {
      return (
        typeof this.getAccount === 'function' &&
        agenteIaPorCaixaLigado(this.getAccount(this.accountId))
      );
    },
    isWahaInbox() {
      return Boolean(this.inbox?.waha_provider);
    },
    // #3669: a tela do canal no desenho novo (topo, menu das partes e Visão geral). Desligada, tudo segue como antes.
    canalConectadoNovo() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.CANAL_CONECTADO_NOVO
      );
    },
    temPortasDeEntrada() {
      return (
        this.canalConectadoNovo &&
        this.isAnInstagramChannel &&
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.INSTAGRAM_PORTAS_DE_ENTRADA
        )
      );
    },
    partesDoCanal() {
      return partesDoCanal(
        this.tabs.map(tab => tab.key),
        { ligacoesNo24h: Boolean(this.inbox.whatsapp_hibrido) }
      );
    },
    parteAtual() {
      return parteDoEndereco(this.partesDoCanal, this.$route.params.tab);
    },
    descricaoDaParte() {
      const parte = this.partesDoCanal.find(
        ({ chave }) => chave === this.parteAtual
      );
      return parte?.frase || parte?.descricao || 'DESCRICAO';
    },
    ehVisaoGeral() {
      return this.parteAtual === VISAO_GERAL;
    },
    ehQuemAtende() {
      return this.canalConectadoNovo && this.parteAtual === 'quem-atende';
    },
    estadoDoCanal() {
      return estadoDoCanal(this.inbox);
    },
    // #3669: o que o topo e o menu dizem. A conexão ao vivo sabe do número errado; a lista de canais, não. Os avisos que só
    // esta tela conhece (Meta, chat do site, Bandwidth) entram quando o canal funciona.
    // O topo já diz que a Meta não respondeu: a saúde, no corpo, não repete o cartão.
    saudeSemRespostaNoTopo() {
      return this.estadoNoTopo === ESTADOS.SAUDE_SEM_RESPOSTA;
    },
    estadoNoTopo() {
      if (!this.canalConectadoNovo) return this.estadoDoCanal;
      if (this.conexaoOutroNumero) return ESTADOS.OUTRO_NUMERO;
      // A Meta pediu para entrar de novo ou recusou o acesso: o cartão do login vem antes de tudo.
      if (this.avisoDoTopo?.estado === ESTADOS.PEDE_LOGIN)
        return ESTADOS.PEDE_LOGIN;
      if (this.estadoDoCanal !== ESTADOS.FUNCIONANDO) return this.estadoDoCanal;
      // Cadastro por terminar na Meta: é ele que conserta o número e o recebimento, então o passo dele vem antes da saúde.
      if (this.avisoDoTopo?.cadastro) return this.avisoDoTopo.estado;
      if (this.saudeSemResposta) return ESTADOS.SAUDE_SEM_RESPOSTA;
      if (this.saudeComProblema) return ESTADOS.VER_SAUDE;
      // Oficial e Twilio: até a saúde responder pela primeira vez, o topo não diz "Funcionando" (#3669, A1).
      if (
        (this.isAWhatsAppCloudChannel || this.shouldShowTwilioHealth) &&
        !this.healthData
      )
        return ESTADOS.CONFERINDO_SAUDE;
      return this.avisoDoTopo?.estado || this.estadoDoCanal;
    },
    // O cartão de aviso só aparece quando é ele que o topo mostra (um problema na saúde vem antes da qualidade, por exemplo).
    avisoNoTopo() {
      const aviso = this.avisoDoTopo;
      // "Já colou o código?" é o próximo passo de quem olha o canal todo: fica na Visão geral. Nas outras partes ele
      // disputaria com a tarefa da parte (e em "No seu site" repetiria o cartão do código), então fica só o selo.
      if (aviso?.acao === 'codigo' && !this.ehVisaoGeral) return null;
      // #3763: quem só vê, dentro da parte Depois de 24 horas, já lê ali o que houve e a quem pedir: o cartão só
      // repetiria. O selo continua "com alerta".
      if (
        aviso?.aba === PARTE_24H &&
        this.soPodeVer &&
        this.parteAtual === PARTE_24H
      )
        return null;
      return aviso?.estado === this.estadoNoTopo ? aviso : null;
    },
    // #3669: a frase da Meta sobre o WhatsApp oficial (qualidade, nome em análise, sem resposta, acesso).
    vereditoDaMeta() {
      if (!this.isAWhatsAppCloudChannel) return null;
      // Pedindo login, a Meta recusa a pergunta pelo mesmo motivo; o cartão do topo já leva ao conserto.
      if (this.estadoDoCanal === ESTADOS.PEDE_LOGIN) return null;
      const veredito = vereditoDaMeta({
        dados: this.healthData,
        erro: this.healthError,
        carregando: true,
      });
      // Cadastro por terminar: o topo leva ao passo, e a Visão geral não diz "Está funcionando" ao mesmo tempo.
      return veredito === VEREDITOS.BOM && this.whatsappRegistrationIncomplete
        ? null
        : veredito;
    },
    // #3669: o cartão do topo quando o canal funciona mas há o que dizer. Cada um com o estado do selo, o tom, a frase e,
    // quando há o que fazer, um passo só (a parte para onde o botão leva).
    avisoDoTopo() {
      if (!this.canalConectadoNovo) return null;
      // #3793 PR 7: a caixa de e-mail tem um cartão por motivo: entrar de novo, renovar a chave, a senha, o endereço do
      // servidor, a instabilidade que volta sozinha e a chave que vence logo.
      if (this.isAnEmailChannel)
        return avisoDoEmail({
          caixa: this.inbox,
          pode: this.canManageIntegrations,
          hoje: new Date(this.agora * 1000),
          idioma: toLocaleTag(this.$i18n.locale),
          t: (chave, valores) => this.$t(chave, valores),
        });
      const texto = (chave, valores) =>
        this.$t(`CANAIS_DE_ATENDIMENTO.CANAL.AVISO.${chave}`, valores);
      // #4012: em Trazer conversas, o cartão do login diz o que continua funcionando (o link) e o que não.
      if (
        this.parteAtual === PARTE_TRAZER &&
        this.estadoDoCanal === ESTADOS.PEDE_LOGIN
      ) {
        const pode = this.podeEntrarNoCanal;
        return {
          estado: ESTADOS.PEDE_LOGIN,
          tom: 'vermelho',
          icone: 'i-lucide-log-in',
          titulo: this.$t(
            `INSTAGRAM_PORTAS.LOGIN.${pode ? 'TITULO' : 'TITULO_SO_VER'}`
          ),
          texto: this.$t(
            `INSTAGRAM_PORTAS.LOGIN.${pode ? 'TEXTO' : 'TEXTO_SO_VER'}`
          ),
          rotulo: pode ? this.$t('INSTAGRAM_PORTAS.LOGIN.BOTAO') : '',
          semPermissao: !pode,
          acao: 'entrar',
        };
      }
      // A Meta pediu para entrar de novo (o login venceu) ou recusou o acesso (a saúde da conta diz): para a pessoa é o
      // mesmo problema, com o mesmo cartão vermelho no topo. Conectado pelo Facebook, o botão abre o login; configurado à
      // mão, leva à chave em Mais ajustes; sem integration_manage, diz a quem pedir.
      const loginDoOficial =
        this.estadoDoCanal === ESTADOS.PEDE_LOGIN &&
        this.isAWhatsAppCloudChannel;
      if (loginDoOficial || this.vereditoDaMeta === VEREDITOS.ACESSO) {
        const peloFacebook = this.isEmbeddedSignupWhatsApp;
        const pode = this.canManageIntegrations;
        let rotulo = '';
        if (pode && peloFacebook)
          rotulo = ['conta', 'recusou'].includes(this.erroDoLogin)
            ? this.$t('CANAIS_DE_ATENDIMENTO.CANAL.LOGIN.DE_NOVO')
            : texto('ACESSO.BOTAO');
        else if (pode) rotulo = texto('ACESSO.BOTAO_MANUAL');
        let frase = 'ACESSO.TEXTO';
        if (!pode) frase = 'ACESSO.TEXTO_SEM_PERMISSAO';
        else if (!peloFacebook) frase = 'ACESSO.TEXTO_MANUAL';
        return {
          estado: ESTADOS.PEDE_LOGIN,
          tom: 'vermelho',
          icone: 'i-lucide-key-round',
          titulo: texto(
            peloFacebook ? 'ACESSO.TITULO' : 'ACESSO.TITULO_MANUAL'
          ),
          texto: texto(frase),
          rotulo,
          semPermissao: !pode,
          acao: peloFacebook ? 'entrar' : undefined,
          aba: peloFacebook ? undefined : 'configuration',
        };
      }
      if (this.estadoDoCanal !== ESTADOS.FUNCIONANDO) return null;
      // B6: falta terminar o cadastro do número na Meta. O mesmo login do Facebook conclui.
      if (this.isAWhatsAppCloudChannel && this.whatsappRegistrationIncomplete) {
        return {
          estado: ESTADOS.COM_ALERTA,
          tom: 'ambar',
          icone: 'i-lucide-clipboard-check',
          titulo: texto('CADASTRO.TITULO'),
          texto: texto('CADASTRO.TEXTO'),
          rotulo: this.canManageIntegrations ? texto('CADASTRO.BOTAO') : '',
          semPermissao: !this.canManageIntegrations,
          acao: 'entrar',
          cadastro: true,
          ponto: true,
        };
      }
      // A3: o número limitado ou o recebimento perdido, com o passo no próprio cartão (o corpo não repete).
      if (this.vereditoDaMeta === VEREDITOS.WEBHOOK) {
        return {
          estado: ESTADOS.VER_SAUDE,
          tom: 'ambar',
          icone: 'i-lucide-inbox',
          titulo: texto('WEBHOOK.TITULO'),
          texto: texto('WEBHOOK.TEXTO'),
          rotulo: this.podeConectar ? texto('WEBHOOK.BOTAO') : '',
          esperando: texto('WEBHOOK.REGISTRANDO'),
          suporte: this.falhasDoRegistro > 1 ? 'REGISTRO' : '',
          // O erro fica no cartão, não num aviso que some: a pessoa volta e ainda sabe o que aconteceu.
          erro: ['', texto('WEBHOOK.ERRO'), texto('WEBHOOK.ERRO_DE_NOVO')][
            Math.min(this.falhasDoRegistro, 2)
          ],
          semPermissao: !this.podeConectar,
          acao: 'registrar',
        };
      }
      if (this.vereditoDaMeta === VEREDITOS.NUMERO) {
        return {
          estado: ESTADOS.VER_SAUDE,
          tom: 'ambar',
          icone: 'i-lucide-shield-alert',
          titulo: texto('NUMERO.TITULO'),
          texto: texto('NUMERO.TEXTO'),
          rotulo: texto('NUMERO.BOTAO'),
          acao: 'link',
          link: GERENCIADOR_DO_WHATSAPP,
        };
      }
      // A5: a Meta restringiu o envio pelo Instagram para todos; não é o canal. O passo é o aviso oficial da Meta.
      if (this.showInstagramRestrictionSettingsBanner) {
        return {
          estado: ESTADOS.COM_ALERTA,
          tom: 'ambar',
          icone: 'i-lucide-triangle-alert',
          titulo: texto('META_RESTRINGIU.TITULO'),
          texto: texto('META_RESTRINGIU.TEXTO'),
          rotulo: texto('META_RESTRINGIU.BOTAO'),
          secundario: true,
          acao: 'link',
          link: this.metaRestrictionStatusUrl,
        };
      }
      if (this.isBandwidthInbox && !this.inbox.bandwidth_oauth_enabled) {
        return {
          estado: ESTADOS.COM_ALERTA,
          tom: 'ambar',
          icone: 'i-lucide-triangle-alert',
          titulo: texto('BANDWIDTH.TITULO'),
          texto: texto('BANDWIDTH.TEXTO'),
          rotulo: this.canManageIntegrations ? texto('BANDWIDTH.BOTAO') : '',
          semPermissao: !this.canManageIntegrations,
          aba: 'configuration',
        };
      }
      const qualidadeBaixa =
        this.vereditoDaMeta === VEREDITOS.QUALIDADE &&
        this.healthData?.quality_rating === 'RED';
      if (this.avisoDoCelular24h && !qualidadeBaixa) {
        return this.avisoDoCelular24h;
      }
      if (this.vereditoDaMeta === VEREDITOS.QUALIDADE) {
        const baixa = this.healthData?.quality_rating === 'RED';
        const nivel = baixa ? 'BAIXA' : 'ALERTA';
        return {
          estado: baixa ? ESTADOS.QUALIDADE_BAIXA : ESTADOS.COM_ALERTA,
          tom: 'ambar',
          icone: baixa ? 'i-lucide-trending-down' : 'i-lucide-triangle-alert',
          titulo: texto(`QUALIDADE_${nivel}.TITULO`),
          texto: texto(`QUALIDADE_${nivel}.TEXTO`),
        };
      }
      if (this.vereditoDaMeta === VEREDITOS.EM_ANALISE) {
        return {
          estado: ESTADOS.EM_ANALISE,
          tom: 'azul',
          icone: 'i-lucide-hourglass',
          titulo: texto('EM_ANALISE.TITULO'),
          texto: texto('EM_ANALISE.TEXTO'),
        };
      }
      // #3687: o chat foi visto no site nos últimos dias, não há o que perguntar. Faz tempo sem visita: o topo diz quantos
      // dias e leva ao código. Nunca visto: pergunta se o código já está no site.
      if (this.isAWebWidgetInbox) {
        const visita = vistoNoSite(this.inbox);
        // O texto pede para abrir o site: o botão abre o site. O código fica no cartão logo abaixo.
        const site = this.inbox.website_url || '';
        if (visita.estado === 'faz_tempo' && site)
          return {
            estado: ESTADOS.COM_ALERTA,
            tom: 'ambar',
            icone: 'i-lucide-clock',
            titulo: texto('SITE_FAZ_TEMPO.TITULO', { dias: visita.dias }),
            texto: texto('SITE_FAZ_TEMPO.TEXTO'),
            rotulo: this.$t(
              'CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ABRIR_SITE'
            ),
            acao: 'link',
            link: site.startsWith('http') ? site : `https://${site}`,
          };
        if (visita.estado === 'nunca')
          return {
            estado: ESTADOS.PRONTO_PARA_O_SITE,
            tom: 'azul',
            icone: 'i-lucide-info',
            titulo: texto('SITE.TITULO'),
            texto: texto('SITE.TEXTO'),
            rotulo: texto('SITE.BOTAO'),
            acao: 'codigo',
          };
      }
      return null;
    },
    // #3669 (telas 30 e 31): o celular que responde depois de 24 horas caiu ou é de outro número. O WhatsApp oficial
    // funciona; o topo fica âmbar e leva à parte. Pausado de propósito e QR Code que venceu sem ser lido não são queda.
    avisoDoCelular24h() {
      if (!this.canalConectadoNovo || !this.mostraParte24h) return null;
      const dados = this.celular24h;
      if (!dados) return null;
      const fase = phaseFor(dados);
      const caiu = fase === 'stopped' && stoppedKeyFor(dados) !== 'EXPIRED';
      if (!caiu && fase !== 'wrong_number') return null;
      const chave = caiu ? 'CAIU' : 'OUTRO';
      // #3763: quem só vê não conecta. No lugar do botão, a quem pedir (o "Escrever para" do cartão).
      const pode = this.podeConectar;
      return {
        estado: ESTADOS.COM_ALERTA,
        tom: 'ambar',
        icone: caiu ? 'i-lucide-unplug' : 'i-lucide-smartphone',
        titulo: this.$t(`CANAL_24H.TOPO.${chave}_TITULO`),
        texto: this.$t(
          caiu && !pode
            ? 'CANAL_24H.TOPO.CAIU_TEXTO_SO_VER'
            : `CANAL_24H.TOPO.${chave}_TEXTO`
        ),
        rotulo: pode ? this.$t(`CANAL_24H.TOPO.${chave}_BOTAO`) : '',
        semPermissao: !pode,
        acao: 'parte',
        aba: PARTE_24H,
      };
    },
    // #3748: um celular que já está conectado continua com a parte, mesmo fora da coexistência: é ali que se desliga.
    celularJaConectado() {
      const status = this.celular24h?.status;
      return Boolean(status) && status !== 'not_connected';
    },
    mostraParte24h() {
      return this.partesDoCanal.some(({ chave }) => chave === PARTE_24H);
    },
    // #3669: quem só pode ver o canal lê, em cada parte, que não muda e quem muda.
    // #3669: o canal tem a aba "Configuração" de sempre; em Mais ajustes ela vai para "Para quem cuida da tecnologia".
    temConfiguracao() {
      return this.partesDoCanal.some(({ abas }) =>
        abas.includes('configuration')
      );
    },
    // Quem chega pelo botão do topo (#codigo-do-canal) ou por um link antigo da aba "Configuração" já o encontra aberto.
    abrirTecnico() {
      return (
        this.$route.hash === BLOCO_DA_CONFIGURACAO ||
        this.$route.params.tab === 'configuration'
      );
    },
    // #3776: o cartão do topo já diz a quem pedir; o aviso de quem só vê fica com a frase e o "Escrever para".
    topoDizQuemResolve() {
      if (!this.soPodeVer) return false;
      if (this.avisoNoTopo) return Boolean(this.avisoNoTopo.semPermissao);
      return pedeQuemResolve({
        estado: this.estadoNoTopo,
        podeConectar: this.podeConectar,
        podeEntrar: this.podeEntrarNoCanal,
      });
    },
    soPodeVer() {
      return this.canalConectadoNovo && !this.podeConectar;
    },
    // #3763: quem lê o celular de depois de 24 horas: a tela nova (quem só vê inclusive) ou quem pode conectar.
    leCelular24h() {
      return this.canalConectadoNovo || this.podeConectar;
    },
    // "Ana Souza ou Bruno Lima": os administradores da conta, a quem pedir. Até três nomes.
    quemMuda() {
      return quemResolve({
        agentes: this.$store.getters['agents/getAgents'],
        eu: this.$store.getters.getCurrentUserID,
        idioma: toLocaleTag(this.$i18n.locale),
        t: (chave, valores) => this.$t(chave, valores),
      });
    },
    // O pedido pronto, por e-mail, ao primeiro administrador da lista: quem só vê toca e escreve.
    pedidoAoAdmin() {
      const eu = this.$store.getters.getCurrentUserID;
      const admin = this.$store.getters['agents/getAgents'].find(
        agente =>
          agente.role === 'administrator' && agente.id !== eu && agente.email
      );
      if (!admin) return null;
      const assunto = this.$t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.ASSUNTO', {
        canal: this.inbox.name,
      });
      const nome = (admin.available_name || admin.name || '').split(' ')[0];
      const corpo = this.$t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.CORPO', {
        nome,
        canal: this.inbox.name,
      });
      return {
        nome,
        // #3762: o aviso do mesmo número monta o próprio pedido (apagar o outro canal) para o mesmo administrador.
        email: admin.email,
        endereco: `mailto:${admin.email}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`,
      };
    },
    // A saúde do oficial ou do Twilio não abriu agora (erro que não é de acesso): o topo oferece conferir de novo.
    saudeSemResposta() {
      return (
        (this.isAWhatsAppCloudChannel || this.shouldShowTwilioHealth) &&
        Boolean(this.healthError) &&
        this.healthError.type !== 'authorization'
      );
    },
    // #3669 (A1): a saúde da conta do WhatsApp oficial ou do Twilio mostra um problema logo abaixo; o topo não fica verde.
    // Oficial: não abriu ou o webhook não está no endereço certo. Twilio: não abriu ou não está saudável.
    saudeComProblema() {
      if (!this.isAWhatsAppCloudChannel && !this.shouldShowTwilioHealth)
        return false;
      if (this.healthError) return true;
      if (!this.healthData) return false;
      if (this.shouldShowTwilioHealth)
        return this.healthData.status !== 'healthy';
      // O que a saúde do oficial pinta de vermelho: número restrito, banido, desconectado ou recusado. A qualidade baixa
      // tem o cartão próprio da Meta, com o que fazer (avisoDoTopo).
      return (
        numeroComProblema(this.healthData) ||
        webhookComProblema(this.healthData)
      );
    },
    // Entrar de novo vale para quem tem integration_manage em todo canal, como no servidor (#3669, C1).
    podeEntrarNoCanal() {
      return this.canManageIntegrations;
    },
    // O problema do canal se resolve na Visão geral (conexão e saúde moram nela): é ela que leva o ponto no menu.
    // Os avisos de um canal que funciona (qualidade, análise, chat do site) não levam ponto: não é problema.
    // O celular de depois de 24 horas caiu: o ponto âmbar fica na parte dele, mesmo quando o topo mostra outra coisa.
    pontosDasPartes() {
      return this.avisoDoCelular24h
        ? { ...this.pontosDoCanal, [PARTE_24H]: 'ambar' }
        : this.pontosDoCanal;
    },
    pontosDoCanal() {
      const estado = this.estadoNoTopo;
      if (
        [
          ESTADOS.EM_CONSERTO,
          ESTADOS.VER_SAUDE,
          ESTADOS.SAUDE_SEM_RESPOSTA,
        ].includes(estado)
      )
        return { [VISAO_GERAL]: 'ambar' };
      if (PROBLEMAS_COM_PONTO.includes(estado))
        return { [VISAO_GERAL]: 'vermelho' };
      // Cadastro por terminar: o canal funciona, mas é problema dele (o aviso da Meta no Instagram, não).
      if (this.avisoNoTopo?.ponto) return { [VISAO_GERAL]: 'ambar' };
      return {};
    },
    // Antes da primeira carga da lista, a tela nova espera (não mostra erro).
    esperandoLista() {
      return (
        this.canalConectadoNovo &&
        !this.inbox.id &&
        !this.listaCarregada &&
        !this.$store.getters['inboxes/getInboxes'].length &&
        !this.listaNaoCarregou
      );
    },
    // O canal do endereço não está na lista: a lista não carregou ou o canal foi apagado.
    canalSemCarga() {
      return !this.uiFlags.isFetching && !this.inbox.id;
    },
    isHorarioUnicoCaixa() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.HORARIO_UNICO_CAIXA
      );
    },
    isInboundEmailEnabled() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.INBOUND_EMAILS
      );
    },
    showContinuityToggle() {
      if (this.isInboundEmailEnabled) return true;
      return this.isOnChatwootCloud;
    },
    isContinuityDisabled() {
      return this.isOnChatwootCloud && !this.isInboundEmailEnabled;
    },
    continuityDescription() {
      if (this.isContinuityDisabled) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL_DISABLED_TEXT'
        );
      }
      return this.$t(
        'INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL_SUB_TEXT'
      );
    },
    selectedTabKey() {
      return this.tabs[this.selectedTabIndex]?.key;
    },
    // AccountHealth renders the structured provider error; TwilioHealth only needs the message.
    healthErrorMessage() {
      return this.healthError?.message || '';
    },
    shouldShowWhatsAppConfiguration() {
      return this.isAWhatsAppCloudChannel;
    },
    // Fork (upgrade 4.20.1, #3120): the header keeps the fork look, only the identifier under the
    // name; the channel name and the "View conversations" button (#16496) stay hidden.
    showUpstreamHeaderExtras() {
      return false;
    },
    isBandwidthInbox() {
      return this.inbox.channel_type === INBOX_TYPES.SMS;
    },
    shouldShowTwilioHealth() {
      return this.isATwilioChannel;
    },
    whatsAppAPIProviderName() {
      if (this.isAWhatsAppCloudChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WHATSAPP_CLOUD');
      }
      if (this.is360DialogWhatsAppChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.360_DIALOG');
      }
      if (this.isATwilioWhatsAppChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.TWILIO');
      }
      return '';
    },
    tabs() {
      let visibleToAllChannelTabs = [
        {
          key: 'inbox-settings',
          name: this.$t('INBOX_MGMT.TABS.SETTINGS'),
        },
        {
          key: 'collaborators',
          name: this.agenteIaPorCaixa
            ? this.$t('AGENTS.CAIXA_USUARIOS.ABA')
            : this.$t('INBOX_MGMT.TABS.COLLABORATORS'),
        },
      ];

      if (this.isWahaInbox) {
        visibleToAllChannelTabs.splice(1, 0, {
          key: 'connection',
          name: this.$t('INBOX_MGMT.TABS.CONNECTION'),
        });
      }

      visibleToAllChannelTabs = [
        ...visibleToAllChannelTabs,
        {
          key: 'business-hours',
          name: this.$t('INBOX_MGMT.TABS.BUSINESS_HOURS'),
        },
        {
          key: 'csat',
          name: this.$t('INBOX_MGMT.TABS.CSAT'),
        },
      ];

      // Atender a ligação do WhatsApp pelo painel (#3502): na conta com as ligações liberadas. A aba diz se a caixa já
      // pode ligar a chave e, se não, por quê e quem resolve.
      if (this.isWahaInbox && this.inbox.waha_ligacoes_na_conta) {
        visibleToAllChannelTabs.splice(
          visibleToAllChannelTabs.findIndex(aba => aba.key === 'csat'),
          0,
          { key: 'ligacoes', name: this.$t('LIGACAO_NO_PAINEL.CAIXA.ABA') }
        );
      }

      // #4012: as portas de entrada do Direct. Só existe na tela nova do canal, como parte.
      if (this.temPortasDeEntrada) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: PARTE_TRAZER,
            name: this.$t(
              'CANAIS_DE_ATENDIMENTO.CANAL.PARTES.trazer-conversas.NOME'
            ),
          },
        ];
      }

      if (this.isAWebWidgetInbox) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'pre-chat-form',
            name: this.$t('INBOX_MGMT.TABS.PRE_CHAT_FORM'),
          },
        ];
      }

      // A Twilio SMS or voice inbox's webhooks are checked on its Health tab; Twilio WhatsApp
      // keeps this tab for template sync
      if (
        this.isATwilioWhatsAppChannel ||
        this.isBandwidthInbox ||
        this.isALineChannel ||
        (this.isAPIInbox && !this.isWahaInbox) ||
        this.isAnEmailChannel ||
        this.shouldShowWhatsAppConfiguration ||
        this.isAWebWidgetInbox
      ) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'configuration',
            name: this.$t('INBOX_MGMT.TABS.CONFIGURATION'),
          },
        ];
      }

      if (
        this.isFeatureEnabledonAccount(this.accountId, FEATURE_FLAGS.AGENT_BOTS)
      ) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'bot-configuration',
            name: this.agenteIaPorCaixa
              ? this.$t('AGENTS.CAIXA_AGENTE_IA.ABA')
              : this.$t('INBOX_MGMT.TABS.BOT_CONFIGURATION'),
          },
        ];
      }
      if (this.shouldShowWhatsAppConfiguration) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'whatsapp-health',
            name: this.$t('INBOX_MGMT.TABS.ACCOUNT_HEALTH'),
          },
        ];
      }

      // #3748: em coexistência aparece "Depois de 24 horas" e não a Ligações da Meta (que não funciona nela); no Cloud
      // direto, o contrário. Sem o campo (servidor antigo), fica como era. Quem só vê (#3763) tem a parte travada no
      // desenho novo; a aba antiga só tem botões de mudar, e para essa pessoa continua fora.
      if (
        this.hybridAvailable &&
        this.leCelular24h &&
        (this.inbox.coexistencia !== false || this.celularJaConectado)
      ) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'whatsapp-api',
            name: this.$t('INBOX_MGMT.TABS.WHATSAPP_API'),
          },
        ];
      }

      if (this.shouldShowTwilioHealth) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'twilio-health',
            name: this.$t('INBOX_MGMT.TABS.ACCOUNT_HEALTH'),
          },
        ];
      }

      if (
        this.isATwilioChannel &&
        this.inbox.phone_number &&
        this.inbox.medium === 'sms' &&
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.CHANNEL_VOICE
        )
      ) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'voice-configuration',
            name: this.$t('INBOX_MGMT.TABS.CALLS'),
          },
        ];
      }

      if (
        this.isAWhatsAppCloudChannel &&
        this.inbox.coexistencia !== true &&
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.CHANNEL_VOICE
        )
      ) {
        visibleToAllChannelTabs = [
          ...visibleToAllChannelTabs,
          {
            key: 'calls-configuration',
            name: this.$t('INBOX_MGMT.TABS.CALLS'),
          },
        ];
      }

      return visibleToAllChannelTabs;
    },
    currentInboxId() {
      return this.$route.params.inboxId;
    },
    // Fork (#3617): a recusa que o canal guardou (PedidoDaMeta), relida depois de cada "Ativar". A passageira, com nova
    // tentativa marcada, não conta: o servidor pede de novo sozinho (mesma regra da parte Ligações, 10 min de folga). A
    // falta de resposta e a falha nossa também não: só a recusa da Meta.
    recusaDasLigacoes() {
      const { status, retry_at: retryAt } = this.inbox.calling_request || {};
      if (status !== 'refused') return false;
      return !retryAt || !this.novaTentativaDasLigacoes;
    },
    // A hora em que o servidor pede as ligações de novo sozinho (recusa passageira ou sem resposta), enquanto vale:
    // o cartão diz para esperar e não oferece "Ativar", que reiniciaria as tentativas. `agora` renova a cada minuto.
    novaTentativaDasLigacoes() {
      const { status, retry_at: retryAt } = this.inbox.calling_request || {};
      if (!['refused', 'no_answer'].includes(status) || !retryAt) return '';
      const vence = Date.parse(retryAt) + 10 * 60 * 1000;
      return vence > this.agora * 1000 ? retryAt : '';
    },
    inbox() {
      return this.$store.getters['inboxes/getInbox'](this.currentInboxId);
    },
    inboxIcon() {
      const { medium, voice_enabled: voiceEnabled } = this.inbox;
      // #2255: o WhatsApp do celular (caixa API do WAHA) leva o ícone do WhatsApp.
      return getInboxIconByType(
        tipoDoIconeDaCaixa(this.inbox),
        medium,
        'line',
        voiceEnabled
      );
    },
    // Na tela nova a aba não muda (selectedTabKey fica parado): vale a parte aberta (#3669, B12).
    bannerMaxWidth() {
      const narrowTabs = ['collaborators', 'bot-configuration'];
      const wideIfWebWidget = ['configuration', 'inbox-settings'];
      if (narrowTabs.some(this.mostraAba)) return 'max-w-4xl';
      if (wideIfWebWidget.some(this.mostraAba)) {
        return this.isAWebWidgetInbox ? 'max-w-7xl' : 'max-w-4xl';
      }
      return 'max-w-7xl';
    },
    inboxName() {
      return this.inbox.name;
    },
    inboxIdentifier() {
      return getInboxIdentifier(this.inbox);
    },
    canLocktoSingleConversation() {
      return (
        this.isASmsInbox ||
        this.isAWhatsAppChannel ||
        this.isAFacebookInbox ||
        this.isAPIInbox ||
        this.isAnInstagramChannel ||
        this.isALineChannel ||
        this.isATiktokChannel ||
        this.isATelegramChannel
      );
    },
    inboxNameLabel() {
      if (this.isAWebWidgetInbox) {
        return this.$t('INBOX_MGMT.ADD.WEBSITE_NAME.LABEL');
      }
      return this.$t('INBOX_MGMT.ADD.CHANNEL_NAME.LABEL');
    },
    inboxNamePlaceHolder() {
      if (this.isAWebWidgetInbox) {
        return this.$t('INBOX_MGMT.ADD.WEBSITE_NAME.PLACEHOLDER');
      }
      return this.$t('INBOX_MGMT.ADD.CHANNEL_NAME.PLACEHOLDER');
    },
    textAreaChannels() {
      if (
        this.isATwilioChannel ||
        this.isATwitterInbox ||
        this.isAFacebookInbox
      )
        return true;
      return false;
    },
    instagramUnauthorized() {
      return this.isAnInstagramChannel && this.inbox.reauthorization_required;
    },
    showInstagramRestrictionSettingsBanner() {
      return this.isMetaMessageSendingDisabled && this.isAnInstagramChannel;
    },
    metaRestrictionStatusUrl() {
      return META_RESTRICTION_STATUS_URL;
    },
    tiktokUnauthorized() {
      return this.isATiktokChannel && this.inbox.reauthorization_required;
    },
    // Check if a instagram inbox exists with the same instagram_id
    hasDuplicateInstagramInbox() {
      const instagramId = this.inbox.instagram_id;
      const instagramInbox =
        this.$store.getters['inboxes/getInstagramInboxByInstagramId'](
          instagramId
        );

      return this.inbox.channel_type === INBOX_TYPES.FB && instagramInbox;
    },
    microsoftUnauthorized() {
      return this.isAMicrosoftInbox && this.inbox.reauthorization_required;
    },
    facebookUnauthorized() {
      return this.isAFacebookInbox && this.inbox.reauthorization_required;
    },
    googleUnauthorized() {
      const isLegacyInbox = ['imap.gmail.com', 'imap.google.com'].includes(
        this.inbox.imap_address
      );

      return (
        (this.isAGoogleInbox || isLegacyInbox) &&
        this.inbox.reauthorization_required
      );
    },
    // O provider_config só vem para o administrador. Para quem entra de novo com integration_manage (#3669, C1), o
    // pedido de login basta: o servidor só o liga em canal conectado pelo Facebook (_inbox.json.jbuilder).
    isEmbeddedSignupWhatsApp() {
      if (this.inbox.provider_config)
        return this.inbox.provider_config.source === 'embedded_signup';
      // Quem tem integration_manage recebe os IDs só quando a caixa veio do cadastro incorporado (#3669, C1).
      if (this.inbox.reauthorization_ids) return true;
      return this.inbox.reauthorization_required === true;
    },
    whatsappUnauthorized() {
      return (
        this.isAWhatsAppCloudChannel &&
        this.isEmbeddedSignupWhatsApp &&
        this.inbox.reauthorization_required
      );
    },
    // Sem integration_manage, a tela só avisa que o canal caiu, sem o botão de reconectar.
    needsReconnection() {
      return (
        this.microsoftUnauthorized ||
        this.facebookUnauthorized ||
        this.googleUnauthorized ||
        this.instagramUnauthorized ||
        this.tiktokUnauthorized ||
        this.whatsappUnauthorized
      );
    },
    // #3669 (auditoria A1): "Está funcionando" só onde há sinal para afirmar: a conexão do WhatsApp do celular e o login
    // de Facebook, Instagram, TikTok, Google e Microsoft. O oficial e o Twilio já dizem como estão na própria saúde;
    // API, Telegram, LINE, SMS e e-mail comum não têm sinal, e a tela não afirma nada.
    semFraseDeFuncionando() {
      if (this.isAWhatsAppCloudChannel || this.isATwilioChannel) return true;
      // #3911: o aviso "Este Instagram já estava aqui" já diz que funciona; o cartão repetiria o recado.
      if (this.jaEraCanal && this.isAnInstagramChannel) return true;
      return !(
        this.isWahaInbox ||
        this.isAFacebookInbox ||
        this.isAnInstagramChannel ||
        this.isATiktokChannel ||
        this.isAGoogleInbox ||
        this.isAMicrosoftInbox
      );
    },
    // #3793 PR 7: o e-mail com o cartão no topo não tem nada embaixo na Visão geral (quem só vê com permissão
    // de pedir ganha o aviso dela ali).
    visaoSoOTopo() {
      if (!this.isAnEmailChannel || !this.avisoNoTopo) return false;
      return !this.soPodeVer || Boolean(this.avisoNoTopo.semPermissao);
    },
    // #3669 (A9): o e-mail comum não diz à tela se ainda recebe. Sem afirmar nada, a Visão geral dá o jeito de conferir (um
    // e-mail de teste) e o passo se ele não chegar. A falha de verdade vem do servidor (#3715).
    fraseNeutra() {
      if (
        !this.isAnEmailChannel ||
        this.isAGoogleInbox ||
        this.isAMicrosoftInbox ||
        !this.inbox.email
      )
        return null;
      // Com IMAP, o que costuma parar é a senha; sem ele, o encaminhamento. Os dois se conferem em Mais ajustes.
      const tipo = this.inbox.imap_enabled ? 'SENHA' : 'ENCAMINHAMENTO';
      return {
        texto: this.$t(
          `CANAIS_DE_ATENDIMENTO.CANAL.VISAO.EMAIL_NEUTRO.${tipo}`,
          {
            email: this.inbox.email,
          }
        ),
        rotulo: this.$t(
          `CANAIS_DE_ATENDIMENTO.CANAL.VISAO.EMAIL_NEUTRO.BOTAO_${tipo}`
        ),
        para: {
          ...this.destinoDaParte('configuration'),
          hash: BLOCO_DA_CONFIGURACAO,
        },
      };
    },
    // #3669: a Meta recusou o acesso de um canal conectado pelo Facebook. O login fica montado para o botão do topo.
    acessoRecusadoPeloFacebook() {
      return (
        this.canalConectadoNovo &&
        this.isEmbeddedSignupWhatsApp &&
        this.vereditoDaMeta === VEREDITOS.ACESSO
      );
    },
    whatsappRegistrationIncomplete() {
      if (
        !this.healthData ||
        !this.isAWhatsAppCloudChannel ||
        !this.isEmbeddedSignupWhatsApp
      ) {
        return false;
      }

      return (
        this.healthData.platform_type === 'NOT_APPLICABLE' ||
        this.healthData.throughput?.level === 'NOT_APPLICABLE'
      );
    },
    showWhatsAppManualMigration() {
      return (
        this.isAWhatsAppCloudChannel &&
        this.isEmbeddedSignupWhatsApp &&
        // Salvar as credenciais da migração pede integration_manage (InboxCredentialGuard).
        this.canManageIntegrations &&
        this.healthData?.is_on_biz_app === false &&
        this.healthError?.type !== 'authorization' &&
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.WHATSAPP_MANUAL_TRANSFER
        )
      );
    },
    // #3687 e #3753 (A): o canal cujo sinal do site a tela mostra. Só existe com a flag da tela nova, num chat do site;
    // a flag, o tipo e o canal podem chegar em qualquer ordem depois de abrir a tela.
    canalDoSinalDoSite() {
      if (!this.canalConectadoNovo || !this.isAWebWidgetInbox) return null;
      return this.inbox?.id || null;
    },
    widgetBuilderStorageKey() {
      return `${LOCAL_STORAGE_KEYS.WIDGET_BUILDER}${this.inbox.id}`;
    },
  },
  watch: {
    // #3687: abriu o canal, outro canal na mesma tela, ou a flag e a lista chegaram depois (em qualquer ordem): o sinal
    // do site vem fresco. A lista pode vir guardada no navegador, sem avisar as outras telas a cada visita ao site.
    canalDoSinalDoSite: {
      handler(canal) {
        if (canal) this.buscarSinalDoSite();
      },
      immediate: true,
    },
    // #3763: a flag da tela nova ou a permissão chegou depois da abertura: agora a consulta vale.
    leCelular24h(le) {
      if (le && !this.celular24h) this.checkHybridAvailability();
    },
    // #3669: a lista que outra parte da tela pediu chegou (ou não): a tela nova sai da espera.
    'uiFlags.isFetching'(buscando, antes) {
      if (!this.canalConectadoNovo || buscando || !antes) return;
      if (this.listaCarregada) return;
      const temLista = this.$store.getters['inboxes/getInboxes'].length > 0;
      this.listaCarregada = temLista;
      this.listaNaoCarregou = !temLista;
    },
    // O login deu certo (o canal não pede mais) ou o canal mudou: a linha de erro sai.
    estadoDoCanal() {
      this.erroDoLogin = '';
      this.falhasDoLogin = 0;
    },
    // Depois do F5 a conta (e a flag) pode chegar depois da tela montar.
    canalConectadoNovo(novo) {
      if (novo && !this.listaCarregada && !this.inbox.id) this.carregarDeNovo();
    },
    $route(to, from) {
      if (to.name === 'settings_inbox_show') {
        const inboxChanged = to.params.inboxId !== from.params.inboxId;
        if (inboxChanged) {
          this.syncInboxData();
          this.setTabFromRouteParam();
          this.openWhatsAppManualMigrationIfRequested();
        }
      }
    },
    inbox: {
      handler(newInbox, oldInbox) {
        if (newInbox?.id !== oldInbox?.id) {
          this.syncInboxData();
          this.fetchHealthData();
          this.checkHybridAvailability();
          this.$nextTick(() => {
            this.setTabFromRouteParam();
            this.openWhatsAppManualMigrationIfRequested();
          });
        } else {
          this.selectedFeatureFlags = newInbox?.selected_feature_flags || [];
        }
      },
      immediate: true,
    },
  },
  mounted() {
    // #3911: o ?ja_era_canal=1 sai do endereço sem remontar a página; no F5 o aviso não volta.
    if (this.jaEraCanal) tirarDoEndereco(['ja_era_canal']);
    document.addEventListener('visibilitychange', this.conferirChatNoSite);
    // Vindo do "Ver o que fazer" de outra parte: desce já e de novo quando a saúde carregar (o que vem antes cresce).
    if (this.$route.hash === '#saude-da-conta') {
      this.descerAoCarregarASaude = true;
      this.descerAteASaude();
    }
    if (this.$store.getters['inboxes/getInboxes'].length) {
      this.listaCarregada = true;
    } else if (this.canalConectadoNovo) {
      this.carregarDeNovo();
    }
    this.fetchSharedData();
    this.openWhatsAppManualMigrationIfRequested();
    this.checkHybridAvailability();
    this.descerSePedido();
  },
  // Cada parte do canal fica guardada (keep-alive): só a parte que está na tela confere o sinal ao voltar à aba.
  activated() {
    document.addEventListener('visibilitychange', this.conferirChatNoSite);
    this.descerSePedido();
  },
  deactivated() {
    document.removeEventListener('visibilitychange', this.conferirChatNoSite);
  },
  beforeUnmount() {
    document.removeEventListener('visibilitychange', this.conferirChatNoSite);
  },
  methods: {
    // #3687 e #3753 (A): a pessoa abre o site para conferir e volta para a aba, em qualquer parte do canal. Busca só o
    // sinal de novo: a visita dela já conta, e a tela fica verde (ou mostra o aviso do código antigo) sozinha. Falhou
    // (sem internet)? A próxima volta à aba tenta de novo. É uma leitura pequena, só na tela nova do canal.
    conferirChatNoSite() {
      if (document.visibilityState === 'visible') this.buscarSinalDoSite();
    },
    buscarSinalDoSite() {
      if (!this.canalDoSinalDoSite) return;
      this.$store
        .dispatch('inboxes/atualizarSinalDoSite', this.canalDoSinalDoSite)
        .catch(() => {});
    },
    // chat#1067: a aba "WhatsApp API" só aparece quando o servidor libera o híbrido para a caixa.
    async checkHybridAvailability() {
      this.hybridAvailable = false;
      this.celular24h = null;
      if (!this.isAWhatsAppCloudChannel) return;
      // #3763: na tela antiga, quem só vê não tem a aba; a consulta ao motor (e o que ela grava) seria à toa.
      if (!this.leCelular24h) return;
      try {
        const { data } = await WhatsappHybridAPI.show(this.inbox.id);
        this.hybridAvailable = Boolean(data.available);
        this.celular24h = data;
      } catch (error) {
        // Só some quando o servidor diz que a caixa não tem o recurso ou que a pessoa não pode vê-lo (#3407, #3763). Qualquer outro
        // erro, o servidor do WhatsApp sem resposta inclusive (#3388), mantém a aba: ela mesma diz que não abriu e tenta de novo.
        this.hybridAvailable = ![401, 403, 404].includes(
          error?.response?.status
        );
      }
      // A aba chega depois da tela: quem veio por um link direto a ela (o "Reconectar a caixa" da ligação, #3748)
      // caía na primeira aba.
      if (this.$route.params.tab === 'whatsapp-api')
        this.setTabFromRouteParam();
    },
    openWhatsAppManualMigrationDialog() {
      this.$refs.whatsappManualMigrationDialog?.open();
    },
    openWhatsAppManualMigrationIfRequested() {
      if (
        this.showWhatsAppManualMigration &&
        this.$route.query.migration === 'whatsapp_manual'
      ) {
        this.$nextTick(() => {
          this.openWhatsAppManualMigrationDialog();
        });
      }
    },
    async transferWhatsAppToManualSetup(form) {
      this.isTransferringWhatsAppToManual = true;
      try {
        const providerConfig = { ...(this.inbox.provider_config || {}) };
        delete providerConfig.source;
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            provider_config: {
              ...providerConfig,
              phone_number_id: form.phoneNumberId,
              business_account_id: form.wabaId,
              api_key: form.accessToken,
              app_secret: form.appSecret,
            },
          },
        };
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_TRANSFER_SUCCESS')
        );
        this.$refs.whatsappManualMigrationDialog?.close();
      } catch (error) {
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_TRANSFER_ERROR')
        );
      } finally {
        this.isTransferringWhatsAppToManual = false;
      }
    },
    async copyWebhookSecret(value) {
      await copyTextToClipboard(value);
      useAlert(
        this.$t(
          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.COPY_SUCCESS'
        )
      );
    },
    async resetWebhookSecret() {
      const response = await this.$store.dispatch(
        'inboxes/resetSecret',
        this.inbox.id
      );
      if (response) {
        useAlert(
          this.$t(
            'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_SUCCESS'
          )
        );
      } else {
        useAlert(
          this.$t(
            'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_ERROR'
          )
        );
      }
    },
    fetchSharedData() {
      this.$store.dispatch('agents/get');
      this.$store.dispatch('teams/get');
      this.$store.dispatch('labels/get');
      this.$store.dispatch('portals/index');
    },
    syncInboxData() {
      if (!this.inbox || !this.inbox.id) return;

      this.avatarUrl = this.inbox.avatar_url;
      this.selectedInboxName = this.inbox.name;
      this.webhookUrl = this.inbox.webhook_url;
      this.greetingEnabled = this.inbox.greeting_enabled || false;
      this.greetingMessage = this.inbox.greeting_message || '';
      this.emailCollectEnabled = this.inbox.enable_email_collect;
      this.senderNameType = this.inbox.sender_name_type;
      this.businessName = this.inbox.business_name;
      this.allowMessagesAfterResolved =
        this.inbox.allow_messages_after_resolved;
      this.continuityViaEmail = this.inbox.continuity_via_email;
      this.channelWebsiteUrl = this.inbox.website_url;
      this.channelWelcomeTitle = this.inbox.welcome_title;
      this.channelWelcomeTagline = this.inbox.welcome_tagline || '';
      this.selectedFeatureFlags = this.inbox.selected_feature_flags || [];
      this.replyTime = this.inbox.reply_time;
      this.locktoSingleConversation = this.inbox.lock_to_single_conversation;
      this.selectedPortalSlug = this.inbox.help_center
        ? this.inbox.help_center.slug
        : '';

      const savedBubbleSettings = LocalStorage.get(
        this.widgetBuilderStorageKey
      );
      if (savedBubbleSettings) {
        this.widgetBubblePosition = savedBubbleSettings.position || 'right';
        this.widgetBubbleType = savedBubbleSettings.type || 'standard';
        this.widgetBubbleLauncherTitle =
          savedBubbleSettings.launcherTitle || '';
      } else {
        this.widgetBubblePosition = 'right';
        this.widgetBubbleType = 'standard';
        this.widgetBubbleLauncherTitle = '';
      }
    },
    async fetchHealthData() {
      if (!this.inbox) return;

      if (!this.isAWhatsAppCloudChannel && !this.shouldShowTwilioHealth) {
        return;
      }

      try {
        this.isLoadingHealth = true;
        const response = await InboxHealthAPI.getHealthStatus(this.inbox.id);
        // O erro só sai quando a resposta chega certa: enquanto pergunta de novo, o topo não fica verde (#3669, A1).
        this.healthError = null;
        this.healthData = response.data;
        this.falhasDaSaude = 0;
      } catch (error) {
        this.falhasDaSaude += 1;
        const apiError = error.response?.data?.error;
        this.healthError =
          typeof apiError === 'object'
            ? apiError
            : {
                type: 'generic',
                message: apiError || error.message,
              };
      } finally {
        this.isLoadingHealth = false;
        if (this.descerAoCarregarASaude) {
          this.descerAoCarregarASaude = false;
          this.descerAteASaude();
        }
      }
    },
    // chat#1217: a caixa ganhou conta e número novos na Meta; recarrega os dois.
    async onWhatsAppAccountSwitched() {
      await this.$store.dispatch('inboxes/get');
      await this.fetchHealthData();
    },
    goToWhatsAppConfiguration() {
      if (this.tabs.some(tab => tab.key === 'configuration')) {
        this.irParaAba('configuration');
      }
    },
    async registerWebhook() {
      if (!this.inbox) return;

      try {
        this.isRegisteringWebhook = true;
        await InboxHealthAPI.registerWebhook(this.inbox.id);
        useAlert(
          this.canalConectadoNovo
            ? this.$t('CANAIS_DE_ATENDIMENTO.CANAL.AVISO.WEBHOOK.SUCESSO')
            : this.$t('INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.REGISTER_SUCCESS')
        );
        this.falhasDoRegistro = 0;
        await this.fetchHealthData();
      } catch (error) {
        // Na tela nova, a frase diz que nada mudou e o que fazer; a mensagem da Meta (em inglês) fica na tela antiga.
        if (this.canalConectadoNovo) {
          // A linha do erro e, da segunda falha em diante, o pedido ao suporte aparecem no próprio cartão.
          this.falhasDoRegistro += 1;
          return;
        }
        // Same as the health fetch: the provider's own message is the actionable part.
        useAlert(
          error.response?.data?.error ||
            error.message ||
            this.$t('INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.REGISTER_ERROR')
        );
      } finally {
        this.isRegisteringWebhook = false;
      }
    },
    // Upgrade 4.20.3 (#3617): o "ativar ligações" do cartão de saúde do upstream. A caixa é relida nos dois casos, para a
    // parte Ligações mostrar o estado novo. Deu certo: aviso de pronto. Falhou (422): o cartão lê o que o canal guardou
    // (recusaDasLigacoes); outra falha leva a mensagem geral. A mensagem crua do servidor não aparece.
    async enableWhatsappCalling() {
      const { id } = this.inbox;
      try {
        this.isEnablingCalling = true;
        await InboxesAPI.enableWhatsappCalling(id);
        useAlert(this.$t('INBOX_MGMT.WHATSAPP_CALLING.ENABLE_SUCCESS'));
        await this.$store.dispatch('inboxes/getItem', id).catch(() => {});
        await this.fetchHealthData();
      } catch (error) {
        await this.$store.dispatch('inboxes/getItem', id).catch(() => {});
        useAlert(
          error.response?.status === 422
            ? this.$t('INBOX_MGMT.WHATSAPP_CALLING.ENABLE_FAILED')
            : this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE')
        );
      } finally {
        this.isEnablingCalling = false;
      }
    },
    handleFeatureFlag(e) {
      this.selectedFeatureFlags = this.toggleInput(
        this.selectedFeatureFlags,
        e.target.value
      );
    },
    toggleInput(selected, current) {
      if (selected.includes(current)) {
        const newSelectedFlags = selected.filter(flag => flag !== current);
        return newSelectedFlags;
      }
      return [...selected, current];
    },
    // #3669: com a tela nova, cada aba de antes aparece dentro da parte que a junta.
    mostraAba(chave) {
      if (!this.canalConectadoNovo) return this.selectedTabKey === chave;
      const parte = this.partesDoCanal.find(
        ({ chave: chaveDaParte }) => chaveDaParte === this.parteAtual
      );
      return Boolean(parte && !parte.refeita && parte.abas.includes(chave));
    },
    destinoDaParte(chave) {
      return {
        name: 'settings_inbox_show',
        params: { ...this.$route.params, tab: chave },
      };
    },
    irParaAba(chave) {
      if (this.canalConectadoNovo) {
        this.$router.push(this.destinoDaParte(chave));
        return;
      }
      this.onTabChange(this.tabs.findIndex(tab => tab.key === chave));
    },
    // #3669: o botão do topo. Pedir login abre o login da plataforma (a faixa antiga fica escondida); o resto leva à
    // conexão, na Visão geral, e põe o foco nela.
    async resolverProblema(destino) {
      if (this.estadoDoCanal === ESTADOS.PEDE_LOGIN) {
        await this.entrarDeNovo();
        return;
      }
      // A saúde não abriu: pergunta de novo ali mesmo.
      if (this.estadoNoTopo === ESTADOS.SAUDE_SEM_RESPOSTA) {
        await this.fetchHealthData();
        return;
      }
      // A saúde mostra um problema: desce até ela, não até "Trocar de conta", que vem antes. Vindo de outra parte, o
      // endereço novo monta outra tela (a chave do keep-alive é o endereço), e é ela que desce, pelo #saude-da-conta.
      if (this.estadoNoTopo === ESTADOS.VER_SAUDE) {
        if (this.ehVisaoGeral) this.descerAteASaude();
        else await this.$router.push({ ...destino, hash: '#saude-da-conta' });
        return;
      }
      if (!this.ehVisaoGeral) await this.$router.push(destino);
      this.$nextTick(() => this.$refs.visaoGeral?.focarConexao?.());
    },
    // Só o erro da plataforma, seguido, leva à Ajuda: cancelar ou escolher a conta errada recomeça a conta.
    loginFalhou(motivo) {
      this.erroDoLogin = motivo || 'outro';
      this.falhasDoLogin =
        this.erroDoLogin === 'outro' ? this.falhasDoLogin + 1 : 0;
    },
    // O login da plataforma, aberto no próprio toque. Canal sem login pela plataforma (WhatsApp oficial configurado à mão,
    // por exemplo): a credencial se troca em Mais ajustes.
    async entrarDeNovo() {
      const login = this.$refs.reautorizar;
      const entrar = login?.requestAuthorization || login?.startLogin;
      if (!entrar) {
        this.irParaAba('configuration');
        return;
      }
      this.abrindoLogin = true;
      this.erroDoLogin = '';
      try {
        await entrar();
      } finally {
        this.abrindoLogin = false;
      }
    },
    descerAteASaude() {
      this.$nextTick(() => {
        const saude = this.$refs.saudeDaConta;
        if (!saude) return;
        saude.scrollIntoView({ block: 'start', behavior: 'smooth' });
        saude.focus({ preventScroll: true });
      });
    },
    // Depois do F5 o menu lateral já pede a lista de canais: aqui só se espera por ela (o watch de uiFlags.isFetching lê
    // o resultado). Pedir de novo carregava a lista duas vezes.
    async carregarDeNovo() {
      if (this.uiFlags.isFetching) return;
      const deu = await this.$store.dispatch('inboxes/get');
      this.listaCarregada = deu;
      this.listaNaoCarregou = !deu;
    },
    // #3669: o botão do cartão de aviso leva à parte do passo (o código do chat, as credenciais do Bandwidth).
    // O bloco do código do chat (e das credenciais do Bandwidth) fica no fim de Mais ajustes. Cada endereço monta uma
    // tela nova, então o pedido de descer vai no endereço e quem desce é a tela que abre.
    seguirAviso() {
      const { acao, aba } = this.avisoDoTopo || {};
      if (acao === 'entrar') {
        this.entrarDeNovo();
        return;
      }
      if (acao === 'codigo') {
        this.$refs.codigoDoChat?.open();
        return;
      }
      if (acao === 'registrar') {
        this.registerWebhook();
        return;
      }
      if (acao === 'link') {
        window.open(this.avisoDoTopo.link, '_blank', 'noopener,noreferrer');
        return;
      }
      if (acao === 'parte') {
        this.$router.push(this.destinoDaParte(aba));
        return;
      }
      // #3793 PR 7 (r1): renovar a chave tem a tela dela, que volta para cá.
      if (acao === 'renovar') {
        this.$router.push({
          name: 'settings_inbox_renovar_chave',
          params: { accountId: this.accountId, inboxId: this.inbox.id },
        });
        return;
      }
      if (!aba) return;
      const { campo } = this.avisoDoTopo;
      this.$router.push({
        ...this.destinoDaParte(aba),
        ...(campo ? { query: { campo } } : {}),
        hash: BLOCO_DA_CONFIGURACAO,
      });
    },
    // O botão do topo leva a um passo em Mais ajustes. A tela desce até ele (o formulário marcado com
    // data-passo-do-aviso, ou o bloco inteiro), põe o cursor no primeiro campo vazio e o contorna até a pessoa digitar:
    // o "Atualizar" de outro formulário fica logo acima e não salva este passo.
    descerSePedido() {
      if (this.$route.hash !== BLOCO_DA_CONFIGURACAO) return;
      this.$nextTick(() => {
        const bloco = this.$refs.blocoDaConfiguracao;
        if (!bloco) return;
        // #3793 PR 7: o cartão do e-mail pede um campo certo (a senha, o endereço do servidor), mesmo já preenchido.
        const pedido = CAMPOS_DO_AVISO.find(
          nome => nome === this.$route.query.campo
        );
        const alvo =
          pedido &&
          bloco.querySelector(`[data-campo-do-aviso="${pedido}"] input`);
        const passo =
          alvo?.closest('form') ||
          bloco.querySelector('[data-passo-do-aviso]') ||
          bloco;
        passo.scrollIntoView({ behavior: 'smooth', block: 'start' });
        const campo =
          alvo ||
          [...passo.querySelectorAll('input')].find(
            entrada => !entrada.readOnly && !entrada.disabled && !entrada.value
          );
        (campo || bloco).focus({ preventScroll: true });
        if (alvo) alvo.select();
        passo.dataset.destaque = '';
        passo.addEventListener(
          'input',
          () => {
            delete passo.dataset.destaque;
          },
          { once: true }
        );
      });
    },
    onTabChange(selectedTabIndex) {
      this.selectedTabIndex = selectedTabIndex;
      this.updateRouteWithoutRefresh(selectedTabIndex);
    },
    updateRouteWithoutRefresh(selectedTabIndex) {
      const tab = this.tabs[selectedTabIndex];
      if (!tab) return;

      const { accountId, inboxId } = this.$route.params;
      const baseUrl = `/app/accounts/${accountId}/settings/inboxes/${inboxId}`;

      // Append the tab key only if it's not the default.
      const newUrl =
        tab.key === 'inbox-settings' ? baseUrl : `${baseUrl}/${tab.key}`;
      // Update URL without triggering route watcher
      window.history.replaceState(null, '', newUrl);
    },
    setTabFromRouteParam() {
      const { tab: tabParam } = this.$route.params;
      if (!tabParam) {
        this.selectedTabIndex = 0;
        return;
      }
      const tabIndex = this.tabs.findIndex(tab => tab.key === tabParam);
      this.selectedTabIndex = tabIndex === -1 ? 0 : tabIndex;
    },
    async updateInbox() {
      const bubbleSettings = {
        position: this.widgetBubblePosition,
        type: this.widgetBubbleType,
        launcherTitle: this.widgetBubbleLauncherTitle,
      };
      LocalStorage.set(this.widgetBuilderStorageKey, bubbleSettings);

      try {
        const payload = {
          id: this.currentInboxId,
          name: this.selectedInboxName?.trim(),
          enable_email_collect: this.emailCollectEnabled,
          allow_messages_after_resolved: this.allowMessagesAfterResolved,
          // #3669: na tela nova, as boas-vindas moram em Horário e mensagens e salvam lá; daqui iria o valor de quando a
          // tela abriu, por cima do que a pessoa acabou de mudar.
          ...(this.canalConectadoNovo
            ? {}
            : {
                greeting_enabled: this.greetingEnabled,
                greeting_message: this.greetingMessage || '',
              }),
          portal_id: this.selectedPortalSlug
            ? this.portals.find(
                portal => portal.slug === this.selectedPortalSlug
              )?.id || null
            : null,
          lock_to_single_conversation: this.locktoSingleConversation,
          sender_name_type: this.senderNameType,
          business_name: this.businessName || null,
          channel: {
            widget_color: this.inbox.widget_color,
            website_url: this.channelWebsiteUrl,
            // O servidor só barra endereço trocado; sem a chave, nem envia (#2027).
            // A caixa do WhatsApp API não tem esse campo na tela: não envia (#3325).
            ...(this.canManageIntegrations && !this.isWahaInbox
              ? { webhook_url: this.webhookUrl }
              : {}),
            welcome_title: this.channelWelcomeTitle || '',
            welcome_tagline: this.channelWelcomeTagline || '',
            selectedFeatureFlags: this.selectedFeatureFlags,
            reply_time: this.replyTime || 'in_a_few_minutes',
            continuity_via_email:
              this.isInboundEmailEnabled && this.continuityViaEmail,
          },
        };
        if (this.avatarFile) {
          payload.avatar = this.avatarFile;
        }
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
        this.showBusinessNameInput = false;
      } catch (error) {
        useAlert(error.message || this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    handleImageUpload({ file, url }) {
      this.avatarFile = file;
      this.avatarUrl = url;
    },
    async handleAvatarDelete() {
      try {
        await this.$store.dispatch(
          'inboxes/deleteInboxAvatar',
          this.currentInboxId
        );
        this.avatarFile = null;
        this.avatarUrl = '';
        useAlert(this.$t('INBOX_MGMT.DELETE.API.AVATAR_SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(
          error.message
            ? error.message
            : this.$t('INBOX_MGMT.DELETE.API.AVATAR_ERROR_MESSAGE')
        );
      }
    },
    toggleSenderNameType(key) {
      this.senderNameType = key;
    },
    onClickShowBusinessNameInput() {
      this.showBusinessNameInput = true;
      this.$nextTick(() => {
        this.$refs.businessNameInput?.focus();
      });
    },
    hideBusinessNameInput() {
      this.showBusinessNameInput = false;
    },
    toggleLockToSingleConversation(value) {
      this.locktoSingleConversation = value;
    },
  },
  validations: {
    webhookUrl: {
      shouldBeUrl,
    },
    selectedInboxName: {},
  },
};
</script>

<template>
  <div
    v-if="uiFlags.isFetching || esperandoLista"
    class="flex items-center justify-center h-full w-full"
  >
    <SpinnerLoader :size="28" class="text-n-blue-9" />
    <span v-if="canalConectadoNovo" class="sr-only" role="status">
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.CARREGANDO') }}
    </span>
  </div>
  <!-- #3669: o canal do endereço não está na lista. Lista vazia: não carregou, dá para tentar de novo. Senão, foi apagado. -->
  <section
    v-else-if="canalConectadoNovo && canalSemCarga"
    class="w-full h-full px-4 py-10 overflow-auto md:px-8"
    data-canal-sem-carga
  >
    <div
      role="alert"
      class="flex flex-col items-start max-w-xl gap-4 p-6 mx-auto shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    >
      <span
        class="grid rounded-xl size-10 place-items-center bg-n-ruby-3 text-n-ruby-11"
        aria-hidden="true"
      >
        <span class="i-lucide-circle-alert size-5" />
      </span>
      <template v-if="listaNaoCarregou">
        <h1 class="m-0 text-xl font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_ABRIU.TITULO') }}
        </h1>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_ABRIU.TEXTO') }}
        </p>
        <button
          type="button"
          data-carregar-de-novo
          class="inline-flex items-center justify-center gap-2 px-5 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          @click="carregarDeNovo"
        >
          <span class="i-lucide-refresh-cw size-4" aria-hidden="true" />
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_ABRIU.BOTAO') }}
        </button>
      </template>
      <template v-else>
        <h1 class="m-0 text-xl font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_EXISTE.TITULO') }}
        </h1>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_EXISTE.TEXTO') }}
        </p>
        <router-link
          :to="{
            name: 'settings_inbox_list',
            params: { accountId: $route.params.accountId },
          }"
          data-ver-meus-canais
          class="inline-flex items-center justify-center gap-2 px-5 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.NAO_EXISTE.BOTAO') }}
        </router-link>
      </template>
    </div>
  </section>
  <!-- #1487: a coluna da grade não passa da largura da tela (no celular, a barra de abas e os cartões esticavam a página). -->
  <div
    v-else
    class="grid grid-cols-[minmax(0,1fr)] h-full flex-grow flex-shrink pr-0 pl-0 w-full min-w-0 settings"
    :class="
      canalConectadoNovo ? 'grid-rows-[minmax(0,1fr)]' : 'grid-rows-[auto_1fr]'
    "
  >
    <SettingIntroBanner
      v-if="!canalConectadoNovo"
      :header-image="inbox.avatarUrl"
      :header-title="inboxName"
    >
      <template v-if="showUpstreamHeaderExtras || inboxIdentifier" #meta>
        <template v-if="showUpstreamHeaderExtras">
          <ChannelName
            :channel-type="inbox.channel_type"
            :medium="inbox.medium"
            :voice-enabled="inbox.voice_enabled"
            class="shrink-0"
          />
          <!-- eslint-disable-next-line @intlify/vue-i18n/no-raw-text -->
          <span v-if="inboxIdentifier" aria-hidden="true">·</span>
        </template>
        <bdi
          v-if="inboxIdentifier"
          dir="auto"
          :title="inboxIdentifier"
          class="truncate text-sm text-n-slate-9"
        >
          {{ inboxIdentifier }}
        </bdi>
      </template>
      <template v-if="showUpstreamHeaderExtras" #actions>
        <router-link
          :to="{
            name: 'inbox_dashboard',
            params: { inbox_id: currentInboxId },
          }"
          class="shrink-0"
        >
          <NextButton
            :label="$t('INBOX_MGMT.VIEW_CONVERSATIONS')"
            icon="i-woot-messages"
            slate
            sm
          />
        </router-link>
      </template>
      <woot-tabs
        class="[&_ul]:p-0 top-px relative"
        :index="selectedTabIndex"
        :border="false"
        @change="onTabChange"
      >
        <woot-tabs-item
          v-for="(tab, index) in tabs"
          :key="tab.key"
          :index="index"
          :name="tab.name"
          :show-badge="false"
          is-compact
        />
      </woot-tabs>
    </SettingIntroBanner>
    <section
      class="w-full overflow-auto"
      :class="canalConectadoNovo ? 'py-4 md:py-8' : 'py-8'"
    >
      <!-- #3669: no desenho novo, o topo do canal e o menu das partes; as abas de antes aparecem dentro da parte delas.
           #3776: a moldura (CascaDoCanal) põe o menu preso na coluna da esquerda no computador e num controle só no
           celular; nas partes, o topo é a faixa enxuta. -->
      <component
        :is="canalConectadoNovo ? 'CascaDoCanal' : 'div'"
        v-bind="
          canalConectadoNovo
            ? {
                partes: partesDoCanal,
                atual: parteAtual,
                pontos: pontosDasPartes,
                destino: destinoDaParte,
                soVer: topoDizQuemResolve,
              }
            : { class: 'max-w-7xl mx-auto w-full' }
        "
      >
        <template v-if="canalConectadoNovo" #topo>
          <TopoDoCanal
            :caixa="inbox"
            :estado="estadoNoTopo"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrarNoCanal"
            :agora="agora"
            :abrindo="
              abrindoLogin ||
              isRegisteringWebhook ||
              (isLoadingHealth && saudeSemResposta)
            "
            :erro-do-login="erroDoLogin"
            :falhas-do-login="falhasDoLogin"
            :quem-resolve="quemMuda"
            :pedido="pecasNaParte > 0 ? null : pedidoAoAdmin"
            :aviso="avisoNoTopo"
            :ajuda="saudeSemResposta && falhasDaSaude > 1"
            :enxuto="!ehVisaoGeral"
            @resolver="resolverProblema"
            @aviso="seguirAviso"
          />
          <CodigoDoChat
            v-if="isAWebWidgetInbox"
            ref="codigoDoChat"
            :codigo="inbox.web_widget_script"
          />
        </template>
        <!-- #3669: quem só pode ver lê a faixa e não consegue mudar nada nas partes de hoje: o contêiner vira um fieldset
             travado (campos e botões). A Visão geral fica livre, porque ali só se lê; os detalhes da Meta têm a trava deles.
             Quem atende também fica livre: as partes dela travam o que salva e deixam abrir e ler (Detalhes, Pessoas).
             Depois de 24 horas e Ligações também (#3791): cada controle trava sozinho, e Pedir ajuda e Ver os últimos 7
             dias seguem funcionando. -->
        <component
          :is="
            canalConectadoNovo && ehVisaoGeral
              ? 'VisaoGeral'
              : soPodeVer && !ehQuemAtende
                ? 'fieldset'
                : 'div'
          "
          ref="visaoGeral"
          :disabled="
            soPodeVer &&
            !ehVisaoGeral &&
            ![
              'mais-ajustes',
              'no-seu-site',
              'trazer-conversas',
              'horario',
              'quem-atende',
              'depois-de-24-horas',
              'ligacoes',
            ].includes(parteAtual)
              ? true
              : undefined
          "
          v-bind="
            canalConectadoNovo && ehVisaoGeral
              ? {
                  estado: estadoNoTopo,
                  partes: partesDoCanal,
                  destino: destinoDaParte,
                  conexaoComProblema,
                  semFraseDeFuncionando,
                  fraseNeutra,
                  soOTopo: visaoSoOTopo,
                }
              : {}
          "
          :class="
            canalConectadoNovo && !ehVisaoGeral ? '-mx-6 min-w-0' : 'min-w-0'
          "
        >
          <template
            v-if="
              canalConectadoNovo &&
              ehVisaoGeral &&
              ((jaEraCanal && isAnInstagramChannel) ||
                (soPodeVer && !avisoNoTopo?.semPermissao))
            "
            #aviso
          >
            <JaEraCanal
              v-if="jaEraCanal && isAnInstagramChannel"
              :caixa="inbox"
              @entendi="jaEraCanal = false"
            />
            <AvisoSoVer
              v-if="soPodeVer && !avisoNoTopo?.semPermissao"
              :quem-muda="quemMuda"
              :pedido="pedidoAoAdmin"
              :sem-quem="topoDizQuemResolve"
            />
          </template>
          <!-- #3669: toda parte abre com o nome dela e uma linha do que tem, como a Visão geral. -->
          <header
            v-if="canalConectadoNovo && !ehVisaoGeral"
            class="flex flex-col gap-1 mx-6 lg:mb-6"
            :class="{ 'mb-6': soPodeVer }"
            data-cabecalho-da-parte
          >
            <!-- #3776: no celular o nome e a linha da parte já estão no TrocarDeParte, logo acima: o nome fica só para
                 leitor de tela, e a linha só no computador. -->
            <h2
              class="m-0 text-2xl font-semibold sr-only text-n-slate-12 lg:not-sr-only"
            >
              {{ $t(`CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parteAtual}.NOME`) }}
            </h2>
            <p class="hidden m-0 text-base text-n-slate-11 lg:block">
              {{
                $t(
                  `CANAIS_DE_ATENDIMENTO.CANAL.PARTES.${parteAtual}.${descricaoDaParte}`
                )
              }}
            </p>
            <AvisoSoVer
              v-if="soPodeVer"
              class="lg:mt-4"
              :quem-muda="quemMuda"
              :pedido="pedidoAoAdmin"
              :sem-quem="topoDizQuemResolve || pecasNaParte > 0"
              :texto="
                parteAtual === 'trazer-conversas' && quemMuda
                  ? $t('INSTAGRAM_PORTAS.LINK.SO_VER', { quem: quemMuda })
                  : ''
              "
            />
          </header>
          <DepoisDe24Horas
            v-if="canalConectadoNovo && parteAtual === 'depois-de-24-horas'"
            :key="`d24-${inbox.id}`"
            class="mx-6 max-w-4xl"
            :inbox="inbox"
            @estado="celular24h = $event"
          />
          <QuemAtende
            v-if="canalConectadoNovo && parteAtual === 'quem-atende'"
            class="mx-6"
            :inbox="inbox"
          />
          <!-- #3669: No seu site trava sozinha quem só vê (fica fora do fieldset travado): copiar e mandar o código seguem. -->
          <NoSeuSite
            v-if="canalConectadoNovo && parteAtual === 'no-seu-site'"
            :key="inbox.id"
            :inbox="inbox"
            :quem-muda="quemMuda"
          />
          <!-- #4012: Trazer conversas também trava sozinha quem só vê: tocar na prévia e pedir ajuda seguem. -->
          <TrazerConversas
            v-if="canalConectadoNovo && parteAtual === 'trazer-conversas'"
            :key="`trazer-${inbox.id}`"
            :inbox="inbox"
          />
          <!-- #3669: Mais ajustes refeita. Ela cuida do modo leitura sozinha (fica fora do fieldset travado), e a aba
               "Configuração" de sempre entra recolhida em "Para quem cuida da tecnologia". -->
          <MaisAjustes
            v-if="canalConectadoNovo && parteAtual === 'mais-ajustes'"
            :inbox="inbox"
            :pode-mudar="podeConectar"
            :pode-integracoes="canManageIntegrations"
            :pode-segredos="canManageTokens"
            :tem-tecnico="temConfiguracao"
            :abrir-tecnico="abrirTecnico"
          >
            <template v-if="temConfiguracao" #tecnico>
              <div
                ref="blocoDaConfiguracao"
                tabindex="-1"
                class="scroll-mt-6 rounded-2xl focus:outline-none data-[destaque]:ring-2 data-[destaque]:ring-n-blue-8 data-[destaque]:ring-offset-8 data-[destaque]:ring-offset-n-background"
              >
                <BandwidthConfiguration
                  v-if="isBandwidthInbox"
                  :key="inbox.id"
                  :inbox="inbox"
                  tela-nova
                />
                <ConfigurationPage v-else :inbox="inbox" />
              </div>
            </template>
          </MaisAjustes>
          <!-- #3669: na tela nova, as credenciais antigas do Bandwidth são um aviso no cartão do topo. -->
          <template v-if="!canalConectadoNovo">
            <InboxReconnectionRequired
              v-if="isBandwidthInbox && !inbox.bandwidth_oauth_enabled"
              :description="
                $t('INBOX_MGMT.ADD.SMS.BANDWIDTH.OAUTH.LEGACY_DESCRIPTION')
              "
              :action-label="$t('INBOX_MGMT.ADD.SMS.BANDWIDTH.OAUTH.MIGRATE')"
              class="mx-6 mb-4"
              :class="bannerMaxWidth"
              @reauthorize="irParaAba('configuration')"
            />
          </template>
          <!-- #3669: com a tela nova, o login fica montado (escondido) em toda parte: o botão do topo o chama no próprio
               toque, sem navegar antes (navegador bloqueia a janela do Facebook aberta longe do toque). -->
          <template v-if="canManageIntegrations">
            <MicrosoftReauthorize
              v-show="!canalConectadoNovo"
              v-if="microsoftUnauthorized"
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
            />
            <FacebookReauthorize
              v-show="!canalConectadoNovo"
              v-if="facebookUnauthorized"
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
            />
            <GoogleReauthorize
              v-show="!canalConectadoNovo"
              v-if="googleUnauthorized"
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
            />
            <InstagramReauthorize
              v-show="!canalConectadoNovo"
              v-if="instagramUnauthorized"
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
            />
            <TiktokReauthorize
              v-show="!canalConectadoNovo"
              v-if="tiktokUnauthorized"
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
            />
            <WhatsappReauthorize
              v-show="!canalConectadoNovo"
              v-if="
                whatsappUnauthorized ||
                acessoRecusadoPeloFacebook ||
                (canalConectadoNovo && whatsappRegistrationIncomplete)
              "
              ref="reautorizar"
              :aviso-no-topo="canalConectadoNovo"
              :whatsapp-registration-incomplete="whatsappRegistrationIncomplete"
              :inbox="inbox"
              class="mb-4"
              :class="bannerMaxWidth"
              @falhou="loginFalhou"
              @entrou="onWhatsAppAccountSwitched"
            />
          </template>
          <Banner
            v-else-if="needsReconnection && !canalConectadoNovo"
            color="ruby"
            class="mx-6 mb-4"
            :class="bannerMaxWidth"
          >
            {{ $t('INBOX_MGMT.RECONNECTION_REQUIRED') }}
            {{ $t('INBOX_MGMT.RECONNECTION_ASK_INTEGRATIONS') }}
          </Banner>
          <template v-if="!canalConectadoNovo || ehVisaoGeral">
            <DuplicateInboxBanner
              v-if="hasDuplicateInstagramInbox"
              :content="$t('INBOX_MGMT.ADD.INSTAGRAM.DUPLICATE_INBOX_BANNER')"
              class="mx-6 mb-4"
              :class="bannerMaxWidth"
            />
            <Banner
              v-if="
                showInstagramRestrictionSettingsBanner && !canalConectadoNovo
              "
              color="amber"
              class="mx-6 mb-4 max-w-4xl"
            >
              <div class="flex items-start gap-3 text-start">
                <Icon
                  icon="i-lucide-triangle-alert"
                  class="flex-shrink-0 size-4 mt-0.5"
                />
                <span>
                  {{
                    $t('INBOX_MGMT.ADD.INSTAGRAM.SETTINGS_RESTRICTED_WARNING')
                  }}
                  <a
                    :href="metaRestrictionStatusUrl"
                    class="link underline"
                    rel="noopener noreferrer nofollow"
                    target="_blank"
                  >
                    {{ $t('INBOX_MGMT.ADD.INSTAGRAM.STATUS_LINK') }}
                  </a>
                </span>
              </div>
            </Banner>
            <WhatsappManualMigrationBanner
              v-if="
                canManage && showWhatsAppManualMigration && !canalConectadoNovo
              "
              class="mx-6 mb-6"
              :class="bannerMaxWidth"
              @start="openWhatsAppManualMigrationDialog"
            />
          </template>

          <div
            v-if="mostraAba('inbox-settings')"
            class="flex flex-col md:flex-row items-center lg:items-start justify-between gap-5 lg:gap-10 mx-6"
          >
            <div
              class="flex-1 flex flex-col min-w-0"
              :class="{
                'max-w-2xl': isAWebWidgetInbox,
                'max-w-4xl': !isAWebWidgetInbox,
              }"
            >
              <div class="flex flex-col gap-1 items-start mb-4">
                <label class="text-heading-3 text-n-slate-12">
                  {{
                    $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_AVATAR.LABEL')
                  }}
                </label>
                <Avatar
                  :src="avatarUrl"
                  :size="64"
                  :icon-name="inboxIcon"
                  name=""
                  :allow-upload="canManage"
                  rounded-full
                  @upload="handleImageUpload"
                  @delete="handleAvatarDelete"
                />
              </div>
              <SettingsFieldSection :label="inboxNameLabel">
                <woot-input
                  v-model="selectedInboxName"
                  class="[&>input]:!mb-0"
                  :class="{ error: v$.selectedInboxName.$error }"
                  :placeholder="inboxNamePlaceHolder"
                  :error="
                    v$.selectedInboxName.$error
                      ? $t('INBOX_MGMT.ADD.CHANNEL_NAME.ERROR')
                      : ''
                  "
                  @blur="v$.selectedInboxName.$touch"
                />
              </SettingsFieldSection>
              <SettingsFieldSection
                v-if="isAPIInbox && !isWahaInbox"
                :label="
                  $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.LABEL')
                "
              >
                <woot-input
                  v-model="webhookUrl"
                  class="[&>input]:!mb-0"
                  :readonly="!canManageIntegrations"
                  :help-text="
                    canManageIntegrations
                      ? ''
                      : $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.ONLY_INTEGRATIONS'
                        )
                  "
                  :class="{ error: v$.webhookUrl.$error }"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.PLACEHOLDER'
                    )
                  "
                  :error="
                    v$.webhookUrl.$error
                      ? $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.ERROR'
                        )
                      : ''
                  "
                  @blur="v$.webhookUrl.$touch"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                v-if="isAPIInbox && inbox.secret"
                :label="
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.LABEL'
                  )
                "
              >
                <AccessToken
                  :value="inbox.secret"
                  :show-reset-button="canManageTokens"
                  @on-copy="copyWebhookSecret"
                  @on-reset="resetWebhookSecret"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                v-if="isAWebWidgetInbox"
                :label="
                  $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_DOMAIN.LABEL')
                "
              >
                <woot-input
                  v-model="channelWebsiteUrl"
                  class="[&>input]:!mb-0"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_DOMAIN.PLACEHOLDER'
                    )
                  "
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                v-if="isAWhatsAppChannel"
                :label="$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.LABEL')"
              >
                <input
                  v-model="whatsAppAPIProviderName"
                  type="text"
                  disabled
                  class="!mb-0"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                :label="$t('INBOX_MGMT.HELP_CENTER.LABEL')"
                :help-text="$t('INBOX_MGMT.HELP_CENTER.SUB_TEXT')"
              >
                <ChoiceSelect
                  v-model="selectedPortalSlug"
                  class="w-fit"
                  :aria-label="$t('INBOX_MGMT.HELP_CENTER.LABEL')"
                  :placeholder="$t('INBOX_MGMT.HELP_CENTER.PLACEHOLDER')"
                  :options="[
                    { value: '', label: $t('INBOX_MGMT.HELP_CENTER.NONE') },
                    ...portals.map(p => ({ value: p.slug, label: p.name })),
                  ]"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                v-if="canLocktoSingleConversation"
                :label="
                  $t('INBOX_MGMT.SETTINGS_POPUP.LOCK_TO_SINGLE_CONVERSATION')
                "
                class="[&>div>div]:justify-end [&>div>div]:flex lg:[&>div:first-child]:h-12 [&>div:first-child]:h-16"
              >
                <template #extra>
                  <LockToSingleConversationPreview
                    :lock-to-single-conversation="locktoSingleConversation"
                    @update="toggleLockToSingleConversation"
                  />
                </template>
              </SettingsFieldSection>

              <SettingsFieldSection
                v-if="isAWebWidgetInbox || isAnEmailChannel"
                :label="$t('INBOX_MGMT.EDIT.SENDER_NAME_SECTION.TITLE')"
                class="[&>div>div]:justify-end [&>div>div]:flex lg:[&>div:first-child]:h-12 [&>div:first-child]:h-16"
              >
                <NextButton
                  v-if="canManage && !showBusinessNameInput"
                  ghost
                  blue
                  sm
                  :label="
                    $t(
                      'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.BUTTON_TEXT'
                    )
                  "
                  @click="onClickShowBusinessNameInput"
                />

                <div
                  v-if="showBusinessNameInput"
                  v-on-clickaway="hideBusinessNameInput"
                  class="flex justify-end gap-2 w-full"
                >
                  <input
                    ref="businessNameInput"
                    v-model="businessName"
                    :placeholder="
                      $t(
                        'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.PLACEHOLDER'
                      )
                    "
                    class="!mb-0"
                    type="text"
                  />
                  <NextButton
                    :label="
                      $t(
                        'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.SAVE_BUTTON_TEXT'
                      )
                    "
                    class="flex-shrink-0"
                    @click="updateInbox"
                  />
                </div>

                <template #extra>
                  <SenderNameExamplePreview
                    :sender-name-type="senderNameType"
                    :business-name="businessName"
                    :is-website-channel="isAWebWidgetInbox"
                    @update="toggleSenderNameType"
                  />
                </template>
              </SettingsFieldSection>

              <SettingsAccordion
                v-if="isAWebWidgetInbox"
                :title="$t('INBOX_MGMT.WIDGET_FEATURES')"
                class="mt-6"
              >
                <SettingsFieldSection
                  :label="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TITLE.LABEL'
                    )
                  "
                >
                  <woot-input
                    v-model="channelWelcomeTitle"
                    class="[&>input]:!mb-0"
                    :placeholder="
                      $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TITLE.PLACEHOLDER'
                      )
                    "
                  />
                </SettingsFieldSection>

                <SettingsFieldSection
                  :label="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TAGLINE.LABEL'
                    )
                  "
                  class="[&>div]:!items-start [&>div>label]:mt-1"
                >
                  <Editor
                    v-model="channelWelcomeTagline"
                    :placeholder="
                      $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TAGLINE.PLACEHOLDER'
                      )
                    "
                    :max-length="255"
                    channel-type="Context::InboxSettings"
                  />
                </SettingsFieldSection>

                <SettingsFieldSection
                  :label="
                    $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.WIDGET_COLOR.LABEL')
                  "
                >
                  <div class="justify-start">
                    <ColorPicker v-model="inbox.widget_color" />
                  </div>
                </SettingsFieldSection>
                <SettingsFieldSection
                  :label="
                    $t('INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE')
                  "
                >
                  <div class="flex items-center gap-6">
                    <div class="flex items-center gap-2">
                      <label
                        for="widget-bubble-position"
                        class="text-n-slate-11 text-heading-3"
                      >
                        {{
                          $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION_LABEL'
                          )
                        }}
                      </label>
                      <ChoiceSelect
                        v-model="widgetBubblePosition"
                        class="w-fit"
                        trigger-id="widget-bubble-position"
                        :aria-label="
                          $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION_LABEL'
                          )
                        "
                        :options="[
                          {
                            label: $t(
                              'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION.LEFT'
                            ),
                            value: 'left',
                          },
                          {
                            label: $t(
                              'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION.RIGHT'
                            ),
                            value: 'right',
                          },
                        ]"
                      />
                    </div>
                    <div class="h-3 w-px bg-n-weak rounded-lg" />
                    <div class="flex items-center gap-2">
                      <label
                        for="widget-bubble-type"
                        class="text-n-slate-11 text-heading-3"
                      >
                        {{
                          $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE_LABEL'
                          )
                        }}
                      </label>
                      <ChoiceSelect
                        v-model="widgetBubbleType"
                        class="w-fit"
                        trigger-id="widget-bubble-type"
                        :aria-label="
                          $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE_LABEL'
                          )
                        "
                        :options="[
                          {
                            label: $t(
                              'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE.STANDARD'
                            ),
                            value: 'standard',
                          },
                          {
                            label: $t(
                              'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE.EXPANDED_BUBBLE'
                            ),
                            value: 'expanded_bubble',
                          },
                        ]"
                      />
                    </div>
                  </div>
                </SettingsFieldSection>

                <SettingsFieldSection
                  :label="
                    $t(
                      'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_LAUNCHER_TITLE.LABEL'
                    )
                  "
                >
                  <woot-input
                    v-model="widgetBubbleLauncherTitle"
                    :placeholder="
                      $t(
                        'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_LAUNCHER_TITLE.PLACE_HOLDER'
                      )
                    "
                    class="[&>input]:!mb-0"
                  />
                </SettingsFieldSection>
                <SettingsFieldSection
                  :label="$t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.TITLE')"
                  :help-text="
                    $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.HELP_TEXT')
                  "
                >
                  <ChoiceSelect
                    v-model="replyTime"
                    class="w-fit"
                    :aria-label="
                      $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.TITLE')
                    "
                    :options="[
                      {
                        value: 'in_a_few_minutes',
                        label: $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_FEW_MINUTES'
                        ),
                      },
                      {
                        value: 'in_a_few_hours',
                        label: $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_FEW_HOURS'
                        ),
                      },
                      {
                        value: 'in_a_day',
                        label: $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_DAY'
                        ),
                      },
                    ]"
                  />
                </SettingsFieldSection>

                <SettingsFieldSection
                  :label="$t('INBOX_MGMT.FEATURES.LABEL')"
                  class="[&>div]:!items-start [&>div>label]:mt-2"
                >
                  <div class="flex flex-col gap-1 items-start">
                    <div class="flex gap-2 pt-2 py-0.5">
                      <input
                        v-model="selectedFeatureFlags"
                        type="checkbox"
                        value="attachments"
                        @input="handleFeatureFlag"
                      />
                      <label for="attachments">
                        {{ $t('INBOX_MGMT.FEATURES.DISPLAY_FILE_PICKER') }}
                      </label>
                    </div>
                    <div class="flex gap-2 py-0.5">
                      <input
                        v-model="selectedFeatureFlags"
                        type="checkbox"
                        value="emoji_picker"
                        @input="handleFeatureFlag"
                      />
                      <label for="emoji_picker">
                        {{ $t('INBOX_MGMT.FEATURES.DISPLAY_EMOJI_PICKER') }}
                      </label>
                    </div>
                    <div class="flex gap-2 py-0.5">
                      <input
                        v-model="selectedFeatureFlags"
                        type="checkbox"
                        value="end_conversation"
                        @input="handleFeatureFlag"
                      />
                      <label for="end_conversation">
                        {{ $t('INBOX_MGMT.FEATURES.ALLOW_END_CONVERSATION') }}
                      </label>
                    </div>
                    <div class="flex gap-2 py-0.5">
                      <input
                        v-model="selectedFeatureFlags"
                        type="checkbox"
                        value="use_inbox_avatar_for_bot"
                        @input="handleFeatureFlag"
                      />
                      <label for="use_inbox_avatar_for_bot">
                        {{ $t('INBOX_MGMT.FEATURES.USE_INBOX_AVATAR_FOR_BOT') }}
                      </label>
                    </div>
                  </div>
                </SettingsFieldSection>
              </SettingsAccordion>

              <SettingsAccordion
                :title="$t('INBOX_MGMT.CHANNEL_PREFERENCES')"
                class="mt-6"
              >
                <SettingsToggleSection
                  v-if="!canalConectadoNovo"
                  v-model="greetingEnabled"
                  :header="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_GREETING_TOGGLE.LABEL'
                    )
                  "
                  :description="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_GREETING_TOGGLE.HELP_TEXT'
                    )
                  "
                >
                  <template v-if="greetingEnabled" #editor>
                    <GreetingsEditor
                      v-model="greetingMessage"
                      :label="
                        $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_GREETING_MESSAGE.LABEL'
                        )
                      "
                      :placeholder="
                        $t(
                          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_GREETING_MESSAGE.PLACEHOLDER'
                        )
                      "
                      :richtext="!textAreaChannels"
                    />
                  </template>
                </SettingsToggleSection>

                <SettingsToggleSection
                  v-if="isAWebWidgetInbox"
                  v-model="emailCollectEnabled"
                  :header="
                    $t('INBOX_MGMT.SETTINGS_POPUP.ENABLE_EMAIL_COLLECT_BOX')
                  "
                  :description="
                    $t(
                      'INBOX_MGMT.SETTINGS_POPUP.ENABLE_EMAIL_COLLECT_BOX_SUB_TEXT'
                    )
                  "
                />

                <SettingsToggleSection
                  v-if="isAWebWidgetInbox"
                  v-model="allowMessagesAfterResolved"
                  :header="
                    $t(
                      'INBOX_MGMT.SETTINGS_POPUP.ALLOW_MESSAGES_AFTER_RESOLVED'
                    )
                  "
                  :description="
                    $t(
                      'INBOX_MGMT.SETTINGS_POPUP.ALLOW_MESSAGES_AFTER_RESOLVED_SUB_TEXT'
                    )
                  "
                />

                <SettingsToggleSection
                  v-if="isAWebWidgetInbox && showContinuityToggle"
                  v-model="continuityViaEmail"
                  :header="
                    $t('INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL')
                  "
                  :description="continuityDescription"
                  :hide-toggle="isContinuityDisabled"
                  :class="
                    isContinuityDisabled ? 'cursor-not-allowed opacity-50' : ''
                  "
                />
              </SettingsAccordion>

              <div
                v-if="canManage"
                class="w-full flex justify-end items-center py-4 mt-2"
              >
                <NextButton
                  v-if="isAPIInbox"
                  type="submit"
                  :disabled="v$.webhookUrl.$invalid"
                  :label="$t('INBOX_MGMT.SETTINGS_POPUP.UPDATE')"
                  :is-loading="uiFlags.isUpdating"
                  @click="updateInbox"
                />
                <NextButton
                  v-else
                  type="submit"
                  :disabled="v$.$invalid"
                  :label="$t('INBOX_MGMT.SETTINGS_POPUP.UPDATE')"
                  :is-loading="uiFlags.isUpdating"
                  @click="updateInbox"
                />
              </div>
            </div>

            <div
              v-if="isAWebWidgetInbox"
              class="flex-1 sticky top-4 self-start max-w-lg flex-shrink-0 w-full min-w-0"
            >
              <div
                class="flex flex-col outline -outline-offset-1 outline-1 outline-n-weak w-full px-3 pt-3 pb-8 bg-n-surface-1 rounded-2xl min-h-[45rem] overflow-hidden"
              >
                <Widget
                  :welcome-heading="channelWelcomeTitle"
                  :welcome-tagline="channelWelcomeTagline"
                  :website-name="selectedInboxName"
                  :logo="avatarUrl"
                  is-online
                  :reply-time="replyTime"
                  :color="inbox.widget_color"
                  :widget-bubble-position="widgetBubblePosition"
                  :widget-bubble-launcher-title="widgetBubbleLauncherTitle"
                  :widget-bubble-type="widgetBubbleType"
                  :web-widget-script="inbox.web_widget_script"
                />
              </div>
            </div>
          </div>

          <div v-if="mostraAba('connection')" class="mx-6 max-w-4xl">
            <!-- #3669: na tela nova, a conexão do celular na Visão geral, com o mesmo QR Code da jornada Conectar. -->
            <ConexaoDoCelular
              v-if="canalConectadoNovo"
              :key="inbox.id"
              :inbox="inbox"
              :estado="estadoDoCanal"
              @problema="conexaoComProblema = $event"
              @outro-numero="conexaoOutroNumero = $event"
            />
            <ConnectionPage v-else :key="inbox.id" :inbox="inbox" />
          </div>
          <div v-if="mostraAba('ligacoes')" class="mx-6 max-w-4xl">
            <LigacoesDaCaixa
              :key="inbox.id"
              :inbox="inbox"
              :tela-nova="canalConectadoNovo"
            />
          </div>
          <div v-if="mostraAba('collaborators')" class="mx-6 max-w-4xl">
            <CollaboratorsPage :inbox="inbox" />
          </div>
          <div
            v-if="mostraAba('configuration')"
            ref="blocoDaConfiguracao"
            tabindex="-1"
            class="mx-6 scroll-mt-6 rounded-2xl focus:outline-none data-[destaque]:ring-2 data-[destaque]:ring-n-blue-8 data-[destaque]:ring-offset-8 data-[destaque]:ring-offset-n-background"
            :class="isAWebWidgetInbox ? 'max-w-7xl' : 'max-w-4xl'"
          >
            <BandwidthConfiguration
              v-if="isBandwidthInbox"
              :key="inbox.id"
              :inbox="inbox"
              :tela-nova="canalConectadoNovo"
            />
            <ConfigurationPage v-else :inbox="inbox" />
          </div>
          <div v-if="mostraAba('voice-configuration')" class="mx-6 max-w-4xl">
            <!-- #3791: a configuração de voz (Twilio) é a tela de sempre, sem modo leitura nem Pedir ajuda: na parte
                 Ligações, fora do fieldset da página, ela leva o próprio. -->
            <fieldset :disabled="soPodeVer" class="contents">
              <VoiceConfigurationPage
                :inbox="inbox"
                @open-business-hours="irParaAba('business-hours')"
              />
            </fieldset>
          </div>
          <div v-if="mostraAba('calls-configuration')" class="mx-6 max-w-4xl">
            <WhatsappCallingPage
              :inbox="inbox"
              :tela-nova="canalConectadoNovo"
              @open-business-hours="irParaAba('business-hours')"
            />
          </div>
          <div v-if="mostraAba('whatsapp-api')" class="mx-6 max-w-4xl">
            <WhatsappHybridPage :inbox="inbox" />
          </div>
          <!-- #3669: no desenho novo, Horário, saudação e pesquisa de satisfação são uma parte só. Ela trava sozinha quem
               só vê (fica fora do fieldset travado): "Pedir ajuda" e "Mudar na conta" seguem funcionando. -->
          <div
            v-if="canalConectadoNovo && parteAtual === 'horario'"
            class="mx-6"
          >
            <HorarioEMensagens :key="inbox.id" :inbox="inbox" />
          </div>
          <div v-if="mostraAba('csat')">
            <CustomerSatisfactionPage :inbox="inbox" />
          </div>
          <div v-if="mostraAba('pre-chat-form')">
            <PreChatFormSettings :inbox="inbox" />
          </div>
          <div v-if="mostraAba('business-hours')">
            <HorarioDoCanal v-if="isHorarioUnicoCaixa" :inbox="inbox" />
            <WeeklyAvailability v-else :inbox="inbox" />
          </div>
          <div v-if="mostraAba('bot-configuration')">
            <AbaAgenteDeIa v-if="agenteIaPorCaixa" :inbox="inbox" />
            <BotConfiguration v-else :inbox="inbox" />
          </div>
          <div v-if="mostraAba('whatsapp-health')">
            <!-- #3669: na tela nova, a frase da Meta; os campos de antes ficam em "Detalhes da Meta", recolhido. Número
                 limitado e mensagens que não chegam têm o passo no cartão do topo. -->
            <div
              ref="saudeDaConta"
              tabindex="-1"
              class="scroll-mt-6 focus:outline-none"
            >
              <component
                :is="canalConectadoNovo ? 'SaudeDaMeta' : 'div'"
                v-bind="
                  canalConectadoNovo
                    ? {
                        veredito: vereditoDaMeta,
                        dados: healthData,
                        tentando: isLoadingHealth,
                        noTopo: saudeSemRespostaNoTopo,
                      }
                    : {}
                "
                @tentar="fetchHealthData"
              >
                <fieldset :disabled="soPodeVer" class="contents">
                  <!-- chat#1217: trocar a caixa de conta do WhatsApp sem perder a caixa -->
                  <WhatsappSwitchAccount
                    :inbox="inbox"
                    :health-data="healthData"
                    @switched="onWhatsAppAccountSwitched"
                  />
                  <AccountHealth
                    :health-data="healthData"
                    :health-error="healthError"
                    :is-embedded-signup="isEmbeddedSignupWhatsApp"
                    :is-registering-webhook="isRegisteringWebhook"
                    :is-enabling-calling="isEnablingCalling"
                    :enable-calling-refused="recusaDasLigacoes"
                    :enable-calling-retry-at="novaTentativaDasLigacoes"
                    @refresh="fetchHealthData"
                    @register-webhook="registerWebhook"
                    @go-to-configuration="goToWhatsAppConfiguration"
                    @enable-calling="enableWhatsappCalling"
                  />
                </fieldset>
              </component>
            </div>
            <!-- #3669 (A4): na tela nova, o convite vem depois da saúde: nunca acima do veredito. -->
            <WhatsappManualMigrationBanner
              v-if="
                canalConectadoNovo && canManage && showWhatsAppManualMigration
              "
              tela-nova
              class="mx-6 mt-6"
              @start="openWhatsAppManualMigrationDialog"
            />
          </div>
          <div
            v-if="mostraAba('twilio-health')"
            ref="saudeDaConta"
            tabindex="-1"
            class="scroll-mt-6 focus:outline-none"
          >
            <TwilioHealth
              :health-data="healthData"
              :is-loading="isLoadingHealth"
              :error="healthErrorMessage"
              :is-registering-webhook="isRegisteringWebhook"
              @register-webhook="registerWebhook"
            />
          </div>
          <WhatsappManualMigrationDialog
            v-if="showWhatsAppManualMigration"
            ref="whatsappManualMigrationDialog"
            :inbox="inbox"
            :is-loading="isTransferringWhatsAppToManual"
            @reconnect="transferWhatsAppToManualSetup"
          />
        </component>
      </component>
    </section>
  </div>
</template>
