<script setup>
import { computed, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useStore } from 'vuex';
import { useElementSize } from '@vueuse/core';
import BackButton from '../BackButton.vue';
import InboxName from '../InboxName.vue';
import MoreActions from './MoreActions.vue';
import Avatar from 'next/avatar/Avatar.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import ConversationCallButton from './ConversationCallButton.vue';
import BotaoLigarWaha from 'dashboard/components-next/call/waha/BotaoLigarWaha.vue';
import CrmConversationCardButton from './CrmConversationCardButton.vue';
import BookingInviteButton from 'dashboard/components-next/Booking/BookingInviteButton.vue';
import PassarParaButton from 'dashboard/components-next/PassarPara/PassarParaButton.vue';
import ConversationCampaignMark from 'dashboard/components-next/CampaignJourney/ConversationCampaignMark.vue';
import BotaoDaLupa from 'dashboard/components-next/conversa-canal/busca/BotaoDaLupa.vue';
import GuiaNoCabecalho from 'dashboard/components/autonomia/guide/GuiaNoCabecalho.vue';
import { BULLET } from 'dashboard/components-next/CampaignJourney/textMarks';
import wootConstants from 'dashboard/constants/globals';
import { conversationListPageURL } from 'dashboard/helper/URLHelper';
import { snoozedReopenTime } from 'dashboard/helper/snoozeHelpers';
import { useInbox } from 'dashboard/composables/useInbox';
import { nomeDoContatoNaTela } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useAoFicar } from 'dashboard/composables/useAoFicar';
import { useRelationshipPermissions } from 'dashboard/composables/useRelationshipPermissions';
import { usePainelNovo } from 'dashboard/components-next/painel-do-contato/usePainelNovo';
import {
  aindaVale,
  conferirNome,
} from 'dashboard/components-next/painel-do-contato/conferirNome';
import CustomerBadge from 'dashboard/components-next/customer-badge/CustomerBadge.vue';
import SeloDePessoaProxima from 'dashboard/components-next/contato-relacao/SeloDePessoaProxima.vue';
import { ehProxima } from 'dashboard/components-next/contato-relacao/relacaoDoContato';
import { usePeleDoTopo } from 'dashboard/components-next/conversa-canal/usePeleDaConversa';
import { useTopoDoInstagram } from 'dashboard/components-next/conversa-canal/instagram/useConversaDoInstagram';
import { useCanOperateConversation } from 'dashboard/composables/useCanOperateConversation';

const props = defineProps({
  chat: {
    type: Object,
    default: () => ({}),
  },
  showBackButton: {
    type: Boolean,
    default: false,
  },
});

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const conversationHeader = ref(null);
// #1702: faixa cinza do WhatsApp na conversa com a cara do canal.
const classesDoTopo = usePeleDoTopo();
// #2079: topo do Direct na conversa do Instagram: foto de 44 px, nome forte e o @usuário.
const topoDoInstagram = useTopoDoInstagram();
const { width } = useElementSize(conversationHeader);
const { isAWebWidgetInbox } = useInbox();

const currentChat = computed(() => store.getters.getSelectedChat);
// Quem só lê (#1800) não liga, não abre o card, não agenda, não passa e não resolve: o servidor recusa tudo isso.
const canOperate = useCanOperateConversation(currentChat);
const accountId = computed(() => store.getters.getCurrentAccountId);

const chatMetadata = computed(() => props.chat.meta);

const backButtonUrl = computed(() => {
  const {
    params: { inbox_id: inboxId, label, teamId, id: customViewId },
    name,
  } = route;

  const conversationTypeMap = {
    conversation_through_mentions: 'mention',
    conversation_through_participating: 'participating',
    conversation_through_unattended: 'unattended',
  };
  return conversationListPageURL({
    accountId: accountId.value,
    inboxId,
    label,
    teamId,
    conversationType: conversationTypeMap[name],
    customViewId,
  });
});

const isHMACVerified = computed(() => {
  if (!isAWebWidgetInbox.value) {
    return true;
  }
  return chatMetadata.value.hmac_verified;
});

const currentContact = computed(() =>
  store.getters['contacts/getContact'](props.chat.meta.sender.id)
);
// Nome que é só telefone sai legível (#2255); só exibição.
const nomeNaTela = computed(() => nomeDoContatoNaTela(currentContact.value));
// #2079: o @usuário do Instagram ao lado do número da conversa.
const usuarioDoInstagram = computed(
  () =>
    topoDoInstagram.value &&
    currentContact.value?.additional_attributes?.social_instagram_user_name
);

// #4009: "Pessoa próxima" é largo. No celular, e no computador com o painel do contato aberto, os selos descem para a
// segunda linha, senão cortam o nome. Lá eles tomam a linha: sai o número, e com o nome da caixa junto, também o @.
// Com "Cliente" junto, sai tudo menos os dois selos.
const LARGURA_DO_SELO_AO_LADO = 640;
const proxima = computed(() => ehProxima(currentContact.value));
const selosEmbaixo = computed(
  () => proxima.value && width.value < LARGURA_DO_SELO_AO_LADO
);
const doisSelos = computed(
  () => selosEmbaixo.value && currentContact.value.contact_type === 'customer'
);

// #4260: com o painel do contato aberto, a coluna da conversa fica estreita também no computador: os botões descem para a
// segunda linha, como no celular, e o nome aparece inteiro. Com a coluna larga, eles também descem quando não cabem ao
// lado do nome (conta com ligação, CRM, agenda e IA).
const topoEstreito = computed(
  () => width.value > 0 && width.value < LARGURA_DO_SELO_AO_LADO
);
const LARGURA_DO_SELO_DA_IA = 1000;
// Tela de 1280: com o painel fechado, "Ligar" e "Agendar" ficam só com o ícone; com ele aberto, o CRM também.
const LARGURA_DE_LIGAR_E_AGENDAR = 800;
const ligarEAgendarSoIcone = computed(
  () => width.value > 0 && width.value < LARGURA_DE_LIGAR_E_AGENDAR
);
const LARGURA_DO_TEXTO_DO_CRM = 480;
const topoApertado = computed(
  () => topoEstreito.value && width.value < LARGURA_DO_TEXTO_DO_CRM
);

// #4260: tocar no nome abre os dados do contato, como no WhatsApp. Com o painel já aberto, não fecha.
const { uiSettings, updateUISettings } = useUISettings();
const painelAberto = computed(() =>
  Boolean(uiSettings.value?.is_contact_sidebar_open)
);
const abrirPainel = () => {
  if (painelAberto.value) return;
  updateUISettings({
    is_contact_sidebar_open: true,
    is_copilot_panel_open: false,
    is_autonomia_copilot_panel_open: false,
  });
};

// #4260: o nome é conferido com o WhatsApp quando a conversa abre. O painel, se abrir, usa a mesma resposta.
const { canManageRelationshipRecords } = useRelationshipPermissions();
const painelNovo = usePainelNovo();
const aoFicar = useAoFicar();
const conferirNomeDoContato = async () => {
  if (!currentContact.value?.id || !painelNovo.value) return;
  if (!canManageRelationshipRecords.value) return;
  const { name: antes } = currentContact.value;
  const pedido = conferirNome(currentContact.value, props.chat.id);
  try {
    const { data } = await pedido;
    // O nome mudou enquanto o servidor respondia: o que está na tela é o mais novo.
    if (aindaVale(pedido) && currentContact.value.name === antes) {
      store.dispatch('contacts/guardarNome', data.payload);
    }
  } catch {
    // Sem a resposta, o nome fica como está.
  }
};
watch(
  () => props.chat.id,
  () => aoFicar(conferirNomeDoContato),
  { immediate: true }
);

const isSnoozed = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.SNOOZED
);

const snoozedDisplayText = computed(() => {
  const { snoozed_until: snoozedUntil } = currentChat.value;
  if (snoozedUntil) {
    return `${t('CONVERSATION.HEADER.SNOOZED_UNTIL')} ${snoozedReopenTime(snoozedUntil)}`;
  }
  return t('CONVERSATION.HEADER.SNOOZED_UNTIL_NEXT_REPLY');
});

const inbox = computed(() => {
  const { inbox_id: inboxId } = props.chat;
  return store.getters['inboxes/getInbox'](inboxId);
});

const hasMultipleInboxes = computed(
  () => store.getters['inboxes/getInboxes'].length > 1
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !currentContact.value?.blocked
);

const copyConversationId = async () => {
  try {
    await copyTextToClipboard(String(props.chat.id));
    useAlert(t('CONVERSATION.HEADER.COPY_ID_SUCCESS'));
  } catch (error) {
    // error
  }
};
</script>

<template>
  <div
    ref="conversationHeader"
    class="flex flex-col gap-2 items-center justify-between flex-1 w-full min-w-0 px-3 pt-1 pb-2 h-24"
    :class="[
      classesDoTopo,
      topoDoInstagram,
      topoEstreito
        ? 'xl:!min-h-24'
        : 'xl:flex-row xl:flex-wrap xl:gap-x-3 xl:py-1.5 xl:!min-h-min',
    ]"
  >
    <div
      class="flex items-center justify-start w-full max-w-full min-w-0"
      :class="{ 'xl:w-auto xl:flex-1 xl:basis-56': !topoEstreito }"
    >
      <BackButton
        v-if="showBackButton"
        :back-url="backButtonUrl"
        :button-label="t('PAINEL_DO_CONTATO.NOME.VOLTAR_PARA_CONVERSAS')"
        so-seta-no-celular
        class="-ms-2 me-2 md:ms-0"
      />
      <!-- O bloco inteiro abre o painel; pelo teclado, quem abre é o botão do nome. -->
      <div
        data-abrir-painel
        class="flex items-center min-w-0 ps-1 pe-2 rounded-xl min-h-11"
        :class="[
          { '-ms-1': !showBackButton },
          !painelAberto && 'cursor-pointer hover:bg-n-alpha-2',
        ]"
        @click="abrirPainel"
      >
        <Avatar
          :name="currentContact.name"
          :src="currentContact.thumbnail"
          :size="topoDoInstagram ? 44 : classesDoTopo ? 40 : 32"
          :rounded-full="!!classesDoTopo || !!topoDoInstagram"
          :status="currentContact.availability_status"
          hide-offline-status
        />
        <div class="flex flex-col items-start min-w-0 ms-2 overflow-hidden">
          <div class="flex flex-row items-center max-w-full gap-1 p-0 m-0">
            <button
              type="button"
              :aria-label="
                t('PAINEL_DO_CONTATO.NOME.ABRIR_PAINEL', { nome: nomeNaTela })
              "
              :aria-expanded="painelAberto"
              class="p-0 text-sm font-medium truncate leading-tight text-n-slate-12"
              :class="{
                '!text-base !text-[#0A0A0A] dark:!text-[#FAFAFA]':
                  classesDoTopo,
                '!text-base !font-semibold !text-[#0C1014] dark:!text-[#F5F5F5]':
                  topoDoInstagram,
              }"
            >
              {{ nomeNaTela }}
            </button>
            <span
              v-if="!painelAberto"
              class="flex-shrink-0 ms-1 i-lucide-chevron-right size-4 text-n-slate-11"
              aria-hidden="true"
            />
            <!-- #3192 — no celular o selo desce para a linha do #número: na
          linha do nome mora o Guia, e o nome não pode sumir. -->
            <SeloDePessoaProxima
              v-if="!selosEmbaixo"
              :contact="currentContact"
            />
            <CustomerBadge
              v-if="!selosEmbaixo"
              :contact="currentContact"
              :show-since="!proxima"
              class="hidden md:inline-flex"
            />
            <fluent-icon
              v-if="!isHMACVerified"
              v-tooltip="$t('CONVERSATION.UNVERIFIED_SESSION')"
              size="14"
              class="text-n-amber-10 my-0 mx-0 min-w-[14px] flex-shrink-0"
              icon="warning"
            />
          </div>

          <div
            class="flex items-center max-w-full gap-1 overflow-hidden text-xs conversation--header--actions text-n-slate-11 text-ellipsis whitespace-nowrap"
          >
            <!-- #3192 — selo primeiro: quem corta com "…" é o @ do Instagram. Sem
          o "desde mm/aaaa": no celular não cabe ao lado do #número. -->
            <SeloDePessoaProxima
              v-if="selosEmbaixo"
              :contact="currentContact"
            />
            <CustomerBadge
              :contact="currentContact"
              :class="{ 'md:hidden': !selosEmbaixo }"
            />
            <span
              v-if="
                usuarioDoInstagram &&
                !doisSelos &&
                !(selosEmbaixo && hasMultipleInboxes)
              "
              class="truncate text-xs text-[#6A717A] dark:text-[#A8A8A8]"
            >
              {{ usuarioDoInstagram }}
            </span>
            <span v-if="usuarioDoInstagram && !selosEmbaixo">{{ BULLET }}</span>
            <button
              v-if="!selosEmbaixo"
              type="button"
              class="hidden truncate text-label-small text-n-slate-11 hover:text-n-slate-12 hover:underline !p-0 cursor-pointer md:inline"
              @click.stop="copyConversationId"
            >
              {{ `#${chat.id}` }}
            </button>
            <!-- No celular o número é só texto: colado no nome, quem errava o toque copiava em vez de abrir. -->
            <span
              v-if="!selosEmbaixo"
              class="truncate text-label-small text-n-slate-11 md:hidden"
            >
              {{ `#${chat.id}` }}
            </span>
            <span v-if="hasMultipleInboxes && !selosEmbaixo">{{ BULLET }}</span>
            <InboxName
              v-if="hasMultipleInboxes && !doisSelos"
              :inbox="inbox"
              class="!mx-0"
            />
            <span v-if="isSnoozed">{{ BULLET }}</span>
            <span v-if="isSnoozed" class="font-medium text-n-amber-10">
              {{ snoozedDisplayText }}
            </span>
            <ConversationCampaignMark
              :attributes="chat.additional_attributes"
            />
          </div>
        </div>
      </div>
      <!-- #3192 — no celular o Guia mora aqui, no canto da linha do nome: a
      bolinha some na conversa, e a linha das ações já vai cheia. -->
      <GuiaNoCabecalho class="ms-auto ps-2" />
    </div>
    <div
      class="flex flex-row items-center justify-start flex-shrink-0 gap-2 w-full header-actions-wrap"
      :class="{ 'xl:w-auto xl:max-w-full': !topoEstreito }"
    >
      <SLACardLabel
        v-if="hasSlaPolicyId"
        :chat="chat"
        show-extended-info
        :parent-width="width"
        class="hidden md:flex"
      />
      <!-- #3408: buscar não muda a conversa, então a lupa aparece também para quem só lê. -->
      <BotaoDaLupa :conversa-id="currentChat.id" />
      <template v-if="canOperate">
        <ConversationCallButton :inbox="inbox" :chat="currentChat" />
        <BotaoLigarWaha
          v-if="inbox.waha_ligacoes_na_conta || inbox.ligar_pelo_hibrido"
          :conversa-id="currentChat.id"
          :contato-id="currentContact.id"
          :contato="{
            nome: nomeNaTela,
            telefone: currentContact.phone_number || '',
            avatar: currentContact.thumbnail || '',
          }"
          :compacto="ligarEAgendarSoIcone"
        />
        <CrmConversationCardButton
          :chat="currentChat"
          :compacto="topoApertado"
        />
        <BookingInviteButton
          :conversation="currentChat"
          :compacto="ligarEAgendarSoIcone"
        />
        <PassarParaButton
          :conversation="currentChat"
          :compacto="topoEstreito"
          :selo-curto="width < LARGURA_DO_SELO_DA_IA"
        />
        <MoreActions :conversation-id="currentChat.id" />
      </template>
    </div>
  </div>
</template>
