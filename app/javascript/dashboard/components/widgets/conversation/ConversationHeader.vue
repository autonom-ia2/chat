<script setup>
import { computed, ref } from 'vue';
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
    class="flex flex-col gap-3 items-center justify-between flex-1 w-full min-w-0 xl:flex-row px-3 pt-3 pb-2 h-24 xl:h-12"
    :class="[classesDoTopo, topoDoInstagram]"
  >
    <div
      class="flex items-center justify-start w-full xl:w-auto max-w-full min-w-0 xl:flex-1"
    >
      <BackButton
        v-if="showBackButton"
        :back-url="backButtonUrl"
        class="me-2"
      />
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
          <span
            class="text-sm font-medium truncate leading-tight text-n-slate-12"
            :class="{
              '!text-base !text-[#0A0A0A] dark:!text-[#FAFAFA]': classesDoTopo,
              '!text-base !font-semibold !text-[#0C1014] dark:!text-[#F5F5F5]':
                topoDoInstagram,
            }"
          >
            {{ nomeNaTela }}
          </span>
          <!-- #3192 — no celular o selo desce para a linha do #número: na
          linha do nome mora o Guia, e o nome não pode sumir. -->
          <SeloDePessoaProxima v-if="!selosEmbaixo" :contact="currentContact" />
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
          <!-- #4009: no xl os botões ficam ao lado e sobra pouco: os dois selos só cabem com o nome curto, e o @ sai. -->
          <template v-if="selosEmbaixo">
            <SeloDePessoaProxima
              :contact="currentContact"
              :class="doisSelos && 'xl:hidden'"
            />
            <SeloDePessoaProxima
              v-if="doisSelos"
              :contact="currentContact"
              curto
              class="hidden xl:inline-flex"
            />
          </template>
          <CustomerBadge
            :contact="currentContact"
            :class="!selosEmbaixo && 'md:hidden'"
          />
          <span
            v-if="
              usuarioDoInstagram &&
              !doisSelos &&
              !(selosEmbaixo && hasMultipleInboxes)
            "
            class="truncate text-xs text-[#6A717A] dark:text-[#A8A8A8]"
            :class="selosEmbaixo && 'xl:hidden'"
          >
            {{ usuarioDoInstagram }}
          </span>
          <span v-if="usuarioDoInstagram && !selosEmbaixo">{{ BULLET }}</span>
          <button
            v-if="!selosEmbaixo"
            type="button"
            class="truncate text-label-small text-n-slate-11 hover:text-n-slate-12 !p-0 cucursor-pointer"
            @click="copyConversationId"
          >
            {{ `#${chat.id}` }}
          </button>
          <span v-if="hasMultipleInboxes && !selosEmbaixo">{{ BULLET }}</span>
          <InboxName
            v-if="hasMultipleInboxes && !doisSelos"
            :inbox="inbox"
            class="!mx-0"
            :class="selosEmbaixo && 'xl:hidden'"
          />
          <span v-if="isSnoozed">{{ BULLET }}</span>
          <span v-if="isSnoozed" class="font-medium text-n-amber-10">
            {{ snoozedDisplayText }}
          </span>
          <ConversationCampaignMark :attributes="chat.additional_attributes" />
        </div>
      </div>
      <!-- #3192 — no celular o Guia mora aqui, no canto da linha do nome: a
      bolinha some na conversa, e a linha das ações já vai cheia. -->
      <GuiaNoCabecalho class="ms-auto ps-2" />
    </div>
    <div
      class="flex flex-row items-center justify-start xl:justify-end flex-shrink-0 gap-2 w-full xl:w-auto header-actions-wrap"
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
        />
        <CrmConversationCardButton :chat="currentChat" />
        <BookingInviteButton :conversation="currentChat" />
        <PassarParaButton :conversation="currentChat" />
        <MoreActions :conversation-id="currentChat.id" />
      </template>
    </div>
  </div>
</template>
