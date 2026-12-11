<script setup>
// #3651 PR 2 — Conectar de outro jeito: o número da Twilio. O formulário de sempre (`channels/Twilio.vue`) no desenho
// da jornada, com o telefone no campo padrão da casa. Os nomes dos campos são os do painel da Twilio, porque é de lá que
// a pessoa copia (a exceção ao "sem termo técnico"). O Messaging Service e a API Key, que pouca gente usa, ficam em "Mais
// opções da Twilio". Os dados não conferem: o aviso fica na tela, com o que a Twilio respondeu e a ajuda. No fim, Quem
// atende; o Pronto diz o passo que só dá para fazer no painel de lá.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import Input from 'dashboard/components-next/input/Input.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { ROTAS, rotaDoPasso } from './jornada';

const props = defineProps({
  // Com o Facebook disponível, o "voltar" leva a ele; sem ele, volta à escolha do canal.
  comFacebook: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.TWILIO.${chave}`, valores);

const nome = ref('');
const telefone = ref('');
const accountSid = ref('');
const authToken = ref('');
const maisOpcoes = ref(false);
const comServico = ref(false);
const servicoSid = ref('');
const comApiKey = ref(false);
const apiKeySid = ref('');

const opcoes = computed(() => [
  { chave: 'SERVICO', ligada: comServico.value },
  { chave: 'API_KEY', ligada: comApiKey.value },
]);
const trocarOpcao = chave => {
  if (chave === 'SERVICO') comServico.value = !comServico.value;
  else comApiKey.value = !comApiKey.value;
};

const tentou = ref(false);
const criando = ref(false);
const respostaDaTwilio = ref('');
const naoCriou = ref(false);
const verResposta = ref(false);

const falta = computed(() => {
  if (!tentou.value) return {};
  return {
    nome: !nome.value.trim(),
    telefone: !comServico.value && !telefone.value,
    servico: comServico.value && !servicoSid.value.trim(),
    accountSid: !accountSid.value.trim(),
    apiKeySid: comApiKey.value && !apiKeySid.value.trim(),
    authToken: !authToken.value.trim(),
  };
});
const algumaFalta = computed(() => Object.values(falta.value).some(Boolean));

const criar = async () => {
  if (criando.value) return;
  tentou.value = true;
  if (algumaFalta.value) return;
  criando.value = true;
  naoCriou.value = false;
  respostaDaTwilio.value = '';
  try {
    const criada = await store.dispatch('inboxes/createTwilioChannel', {
      twilio_channel: {
        name: nome.value.trim(),
        medium: 'whatsapp',
        account_sid: accountSid.value.trim(),
        api_key_sid: comApiKey.value ? apiKeySid.value.trim() : '',
        auth_token: authToken.value.trim(),
        messaging_service_sid: comServico.value ? servicoSid.value.trim() : '',
        phone_number: comServico.value ? null : telefone.value,
      },
    });
    await store.dispatch('inboxes/get');
    router.replace(
      rotaDoPasso({ ...route, query: {} }, ROTAS.QUEM, Number(criada.id))
    );
  } catch (erro) {
    respostaDaTwilio.value = parseAPIErrorResponse(erro) || '';
    naoCriou.value = true;
  } finally {
    criando.value = false;
  }
};

const voltar = computed(() =>
  props.comFacebook
    ? {
        para: { name: route.name, params: route.params, query: {} },
        rotulo: t('CANAIS_DE_ATENDIMENTO.CONECTAR.OFICIAL.VOLTAR_AO_FACEBOOK'),
      }
    : null
);
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    oficial
    :titulo="tk('TITULO')"
    :voltar="voltar"
    :volta-para-a-escolha="!comFacebook"
  >
    <template #apoio>
      <p>{{ tk('APOIO') }}</p>
    </template>

    <form
      data-conectar-twilio
      novalidate
      class="flex flex-col gap-7 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
      @submit.prevent="criar"
    >
      <div class="flex flex-col gap-1.5">
        <h2 class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12">
          {{ tk('COPIE') }}
        </h2>
        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{ tk('COPIE_APOIO') }}
        </p>
      </div>

      <div class="grid grid-cols-1 gap-5 md:grid-cols-2">
        <Input
          v-model="nome"
          data-campo="nome"
          custom-input-class="!h-11"
          wrap-message
          :label="tk('NOME.ROTULO')"
          :placeholder="tk('NOME.EXEMPLO')"
          :message="falta.nome ? tk('NOME.FALTA') : tk('NOME.AJUDA')"
          :message-type="falta.nome ? 'error' : 'info'"
        />
        <CampoDeTelefone
          v-if="!comServico"
          alto
          v-model="telefone"
          :label="tk('TELEFONE.ROTULO')"
          :rotulo-do-pais="tk('TELEFONE.PAIS')"
          :ajuda="tk('TELEFONE.AJUDA')"
          :erro="falta.telefone ? tk('TELEFONE.FALTA') : ''"
        />
        <Input
          v-else
          v-model="servicoSid"
          data-campo="servico"
          custom-input-class="!h-11"
          wrap-message
          :label="tk('SERVICO.ROTULO')"
          :placeholder="tk('SERVICO.EXEMPLO')"
          :message="falta.servico ? tk('FALTA_CAMPO') : ''"
          :message-type="falta.servico ? 'error' : 'info'"
        />
        <Input
          v-model="accountSid"
          data-campo="account-sid"
          custom-input-class="!h-11"
          wrap-message
          :label="tk('ACCOUNT_SID.ROTULO')"
          :placeholder="tk('ACCOUNT_SID.EXEMPLO')"
          :message="falta.accountSid ? tk('FALTA_CAMPO') : ''"
          :message-type="falta.accountSid ? 'error' : 'info'"
        />
        <Input
          v-if="comApiKey"
          v-model="apiKeySid"
          data-campo="api-key-sid"
          custom-input-class="!h-11"
          wrap-message
          :label="tk('API_KEY.ROTULO')"
          :placeholder="tk('API_KEY.EXEMPLO')"
          :message="falta.apiKeySid ? tk('FALTA_CAMPO') : ''"
          :message-type="falta.apiKeySid ? 'error' : 'info'"
        />
        <Input
          v-model="authToken"
          data-campo="auth-token"
          type="password"
          custom-input-class="!h-11"
          wrap-message
          :label="
            comApiKey
              ? tk('AUTH_TOKEN.ROTULO_API_KEY')
              : tk('AUTH_TOKEN.ROTULO')
          "
          :placeholder="tk('AUTH_TOKEN.EXEMPLO')"
          :message="falta.authToken ? tk('FALTA_CAMPO') : ''"
          :message-type="falta.authToken ? 'error' : 'info'"
        />
      </div>

      <div class="flex flex-col gap-3">
        <button
          type="button"
          data-mais-opcoes
          :aria-expanded="maisOpcoes"
          aria-controls="conectar-twilio-mais-opcoes"
          class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold rounded-lg min-h-11 text-n-slate-12 hover:text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="maisOpcoes = !maisOpcoes"
        >
          {{ tk('MAIS_OPCOES') }}
          <span
            class="size-5"
            :class="
              maisOpcoes ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
            "
            aria-hidden="true"
          />
        </button>
        <div
          v-if="maisOpcoes"
          id="conectar-twilio-mais-opcoes"
          class="flex flex-col gap-2"
        >
          <label
            v-for="opcao in opcoes"
            :key="opcao.chave"
            :data-opcao="opcao.chave"
            class="flex items-start gap-3 px-4 py-3 cursor-pointer min-h-14 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-2 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
          >
            <Checkbox
              class="mt-0.5"
              :model-value="opcao.ligada"
              @update:model-value="trocarOpcao(opcao.chave)"
            />
            <span class="flex flex-col min-w-0 gap-0.5">
              <span class="text-base font-semibold text-n-slate-12">
                {{ tk(`${opcao.chave}.TITULO`) }}
              </span>
              <span class="text-sm leading-relaxed text-n-slate-11">
                {{ tk(`${opcao.chave}.TEXTO`) }}
              </span>
            </span>
          </label>
        </div>
      </div>

      <AvisoDaJornada
        v-if="naoCriou"
        data-nao-criou
        alerta
        :titulo="tk('NAO_CRIOU.TITULO')"
        :texto="tk('NAO_CRIOU.TEXTO')"
      >
        <template #acoes>
          <PedirAjudaAEquipe motivo="TWILIO_NAO_CONFERE" oficial />
        </template>
        <template v-if="respostaDaTwilio" #rodape>
          <button
            type="button"
            data-ver-resposta
            :aria-expanded="verResposta"
            class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="verResposta = !verResposta"
          >
            {{ tk('NAO_CRIOU.VER_RESPOSTA') }}
            <span
              class="size-4"
              :class="
                verResposta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <p
            v-if="verResposta"
            data-resposta
            class="p-3 m-0 text-sm break-words rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          >
            {{ respostaDaTwilio }}
          </p>
        </template>
      </AvisoDaJornada>

      <p
        v-if="algumaFalta"
        role="alert"
        data-falta-campo
        class="flex items-start gap-2 m-0 text-base font-semibold text-n-ruby-11"
      >
        <span
          class="i-lucide-circle-alert size-5 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ tk('FALTA_ALGUM') }}
      </p>

      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-conferir-e-continuar
          tipo="submit"
          seta
          :carregando="criando"
          :rotulo="tk('CONTINUAR')"
        />
      </div>
    </form>
  </MolduraDaJornada>
</template>
