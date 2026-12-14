<script setup>
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store.js';
import {
  autorDoEco,
  ehEcoDoCelular,
  nomeDoAgente,
} from 'dashboard/components-next/conversa-canal/ecoDoCelular';
import { useCaixaDoConector } from 'dashboard/components-next/conversa-canal/useCaixaDoConector';

import SearchResultMessageItem from './SearchResultMessageItem.vue';
import SearchResultSection from './SearchResultSection.vue';
import MessageContent from './MessageContent.vue';

defineProps({
  messages: {
    type: Array,
    default: () => [],
  },
  query: {
    type: String,
    default: '',
  },
  isFetching: {
    type: Boolean,
    default: false,
  },
  showTitle: {
    type: Boolean,
    default: true,
  },
});
const { t } = useI18n();

const accountId = useMapGetter('getCurrentAccountId');

const agentePorId = useMapGetter('agents/getAgentById');
const ehDoConector = useCaixaDoConector();

// Mandada pelo celular numa caixa WAHA (#1941): quem atendia na hora, nunca o remetente, que é
// o dono da chave de conexão. Sem ninguém atribuído, "Equipe", como na lista de conversas.
const nomeDoEco = message =>
  nomeDoAgente(autorDoEco(message.contentAttributes, agentePorId.value)) ||
  t('LISTA_DE_CONVERSAS.PREFIXO.EQUIPE');

const getName = message => {
  if (
    ehEcoDoCelular(message?.contentAttributes) &&
    ehDoConector(message.inboxId)
  ) {
    return nomeDoEco(message);
  }
  return message && message.sender && message.sender.name
    ? message.sender.name
    : t('SEARCH.BOT_LABEL');
};
</script>

<template>
  <SearchResultSection
    :title="$t('SEARCH.SECTION.MESSAGES')"
    :empty="!messages.length"
    :query="query"
    :show-title="showTitle"
    :is-fetching="isFetching"
  >
    <ul v-if="messages.length" class="space-y-3 list-none">
      <li v-for="message in messages" :key="message.id">
        <SearchResultMessageItem
          :id="message.conversationId"
          :account-id="accountId"
          :inbox-id="message.inboxId"
          :created-at="message.createdAt"
          :message-id="message.id"
          :is-private="message.private"
          :attachments="message.attachments"
        >
          <MessageContent
            :author="getName(message)"
            :message="message"
            :search-term="query"
          />
        </SearchResultMessageItem>
      </li>
    </ul>
  </SearchResultSection>
</template>
