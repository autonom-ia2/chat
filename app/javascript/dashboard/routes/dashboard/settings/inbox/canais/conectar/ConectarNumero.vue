<script setup>
// #3651 — Conectar, parte 1: o número do WhatsApp do celular, quem responde (pessoas ou agente de IA) e o nome do canal.
// As mesmas regras do formulário de sempre (channels/WhatsappApi.vue): o canal é criado no "Continuar", e com agente de
// IA o nome do canal é o próprio número. O que muda: o erro fica na tela, colado no que precisa ser consertado, com o
// botão que resolve, em vez de um aviso que some em segundos.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import Input from 'dashboard/components-next/input/Input.vue';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import PedirAjudaAEquipe from './PedirAjudaAEquipe.vue';
import { ROTAS } from './jornada';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const globalConfig = useMapGetter('globalConfig/get');

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.NUMERO.${chave}`, valores);

const comIa = ref(false);
const nome = ref('');
// Vazio enquanto o número não é válido no país escolhido; quem confere de novo é o servidor.
const telefone = ref('');
const tentou = ref(false);
const criando = ref(false);

// O número já está em uso: `this_account` (já tem canal nesta conta, em `canalExistente`), `other_account` (num canal de
// outra conta) ou `outside` (fora daqui). A tela diz onde ele está e o próximo passo.
const emUso = ref('');
const canalExistente = ref(null);
const EM_USO = {
  phone_in_another_account: 'other_account',
  phone_in_use_outside: 'outside',
};
// O canal não foi criado: 'INVALIDO' (o servidor recusou o número), 'NAO_LIGADO' (a conta não tem o WhatsApp do
// celular), 'SISTEMA_FORA' (o serviço de conexão não respondeu) ou 'NAO_CRIOU' (qualquer outra falha).
const falha = ref('');
const FALHAS = {
  invalid_phone: 'INVALIDO',
  integration_not_configured: 'NAO_LIGADO',
  account_token_missing: 'NAO_LIGADO',
  engine_unavailable: 'SISTEMA_FORA',
};
watch(telefone, () => {
  emUso.value = '';
  canalExistente.value = null;
  falha.value = '';
});

const erroDoTelefone = computed(() => {
  if (falha.value === 'INVALIDO') return tk('TELEFONE.INVALIDO');
  return tentou.value && !telefone.value ? tk('TELEFONE.FALTA') : '';
});
const faltaONome = computed(
  () => tentou.value && !comIa.value && !nome.value.trim()
);
const temEmailDaEquipe = computed(
  () => !!globalConfig.value?.whatsappConnectionHelpEmail?.trim()
);

const formulario = ref(null);
const CAMPO_DO_NUMERO =
  '[data-numero-do-telefone] input, input[data-numero-do-telefone]';
const CAMPO_DO_NOME = '[data-nome-do-canal] input';
// O campo com problema vem para o meio da tela, com o cursor nele: no celular, o erro do número fica acima do botão.
const focar = async seletor => {
  await nextTick();
  const campo = formulario.value?.querySelector(seletor);
  campo?.focus();
  campo?.scrollIntoView?.({ block: 'center' });
};
const focarNoNumero = () => {
  emUso.value = '';
  return focar(CAMPO_DO_NUMERO);
};

// O canal que já existe pode estar conectado e em uso: abre nas configurações dele, na aba da conexão.
const abrirExistente = () =>
  router.push({
    name: 'settings_inbox_show',
    params: {
      accountId: route.params.accountId,
      inboxId: canalExistente.value.id,
      tab: 'connection',
    },
  });

const criar = async () => {
  if (criando.value) return;
  tentou.value = true;
  if (!telefone.value || faltaONome.value) {
    focar(telefone.value ? CAMPO_DO_NOME : CAMPO_DO_NUMERO);
    return;
  }

  criando.value = true;
  emUso.value = '';
  falha.value = '';
  try {
    const { data } = await WahaInboxAPI.create({
      phone: telefone.value,
      name: comIa.value ? telefone.value : nome.value.trim(),
      aiAgent: comIa.value,
    });
    await store.dispatch('inboxes/get');
    if (data.existing) {
      canalExistente.value = { id: data.id, name: data.name };
      emUso.value = 'this_account';
      return;
    }
    // `replace`: o "voltar" do navegador não cai de novo neste formulário, que criaria outro canal.
    router.replace({
      name: ROTAS.CONECTAR,
      params: { accountId: route.params.accountId, inbox_id: data.id },
      query: comIa.value ? { ia: '1' } : {},
    });
  } catch (erro) {
    const codigo = erro?.response?.data?.error;
    if (EM_USO[codigo]) emUso.value = EM_USO[codigo];
    else falha.value = FALHAS[codigo] || 'NAO_CRIOU';
  } finally {
    criando.value = false;
  }
};

const MODOS = [
  { ia: false, chave: 'PESSOAS', icone: 'i-lucide-users' },
  { ia: true, chave: 'IA', icone: 'i-lucide-bot' },
];
</script>

<template>
  <MolduraDaJornada :passo="1" :titulo="tk('TITULO')" volta-para-a-escolha>
    <template #apoio>
      <p>{{ tk('APOIO') }}</p>
    </template>

    <form
      ref="formulario"
      data-conectar-numero
      novalidate
      class="flex flex-col gap-7 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
      @submit.prevent="criar"
    >
      <div class="flex flex-col gap-1.5">
        <h2 class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12">
          {{ tk('PERGUNTA') }}
        </h2>
        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{ tk('PERGUNTA_APOIO') }}
        </p>
      </div>

      <div class="max-w-xl">
        <CampoDeTelefone
          v-model="telefone"
          :label="tk('TELEFONE.ROTULO')"
          :rotulo-do-pais="tk('TELEFONE.PAIS')"
          :ajuda="tk('TELEFONE.AJUDA')"
          :erro="erroDoTelefone"
          alto
        />
      </div>

      <AvisoDaJornada
        v-if="emUso === 'this_account' && canalExistente"
        data-em-uso="this_account"
        alerta
        :titulo="
          tk('REPETIDO.ESTA_CONTA_TITULO', { nome: canalExistente.name })
        "
        :texto="tk('REPETIDO.ESTA_CONTA_TEXTO', { nome: canalExistente.name })"
      >
        <template #acoes>
          <BotaoDaJornada
            data-abrir-existente
            :rotulo="tk('REPETIDO.ABRIR', { nome: canalExistente.name })"
            seta
            @click="abrirExistente"
          />
          <BotaoDaJornada
            data-usar-outro
            secundario
            :rotulo="tk('REPETIDO.USAR_OUTRO')"
            @click="focarNoNumero"
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="emUso"
        :data-em-uso="emUso"
        alerta
        :titulo="
          emUso === 'other_account'
            ? tk('REPETIDO.OUTRA_CONTA_TITULO')
            : tk('REPETIDO.OUTRO_SISTEMA_TITULO')
        "
        :texto="
          emUso === 'other_account'
            ? tk('REPETIDO.OUTRA_CONTA_TEXTO')
            : tk('REPETIDO.OUTRO_SISTEMA_TEXTO')
        "
      >
        <template #acoes>
          <PedirAjudaAEquipe
            :motivo="
              emUso === 'other_account' ? 'OUTRA_CONTA' : 'OUTRO_SISTEMA'
            "
            :numero="telefone"
            principal
          />
          <BotaoDaJornada
            data-usar-outro
            secundario
            :rotulo="tk('REPETIDO.USAR_OUTRO')"
            @click="focarNoNumero"
          />
          <BotaoDaJornada
            data-tentar-de-novo
            secundario
            :carregando="criando"
            :rotulo="tk('REPETIDO.JA_LIBERARAM')"
            @click="criar"
          />
        </template>
      </AvisoDaJornada>

      <fieldset class="flex flex-col gap-3 p-0 m-0 border-0 min-w-0">
        <legend class="p-0 mb-3 text-base font-semibold text-n-slate-12">
          {{ tk('QUEM_RESPONDE.ROTULO') }}
        </legend>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label
            v-for="modo in MODOS"
            :key="modo.chave"
            :data-modo="modo.chave"
            class="relative flex items-start gap-3 p-4 transition cursor-pointer rounded-2xl ring-1 ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
            :class="
              comIa === modo.ia
                ? 'bg-n-blue-2 ring-2 ring-n-blue-9'
                : 'bg-n-solid-1 ring-n-slate-7 hover:bg-n-alpha-2'
            "
          >
            <input
              v-model="comIa"
              type="radio"
              name="quem-responde"
              :value="modo.ia"
              class="mt-1 border-2 rounded-full appearance-none size-5 shrink-0 border-n-slate-8 bg-n-solid-1 checked:border-[6px] checked:border-n-brand focus:outline-none"
            />
            <span class="flex flex-col min-w-0 gap-0.5">
              <span
                class="flex items-center gap-2 text-base font-semibold text-n-slate-12"
              >
                <span
                  class="size-5 shrink-0 text-n-slate-11"
                  :class="modo.icone"
                  aria-hidden="true"
                />
                {{ tk(`QUEM_RESPONDE.${modo.chave}`) }}
              </span>
              <span class="text-sm leading-relaxed text-n-slate-11">
                {{ tk(`QUEM_RESPONDE.${modo.chave}_TEXTO`) }}
              </span>
            </span>
          </label>
        </div>
        <p class="m-0 text-sm text-n-slate-11">
          {{ tk('QUEM_RESPONDE.AJUDA') }}
        </p>
      </fieldset>

      <p
        v-if="comIa"
        data-nome-com-ia
        class="flex items-start gap-2 m-0 text-base leading-relaxed text-n-slate-11"
      >
        <span class="i-lucide-info size-5 shrink-0 mt-0.5" aria-hidden="true" />
        {{ tk('NOME.COM_IA') }}
      </p>
      <div v-else class="max-w-xl" data-nome-do-canal>
        <Input
          v-model="nome"
          custom-input-class="!h-11"
          :label="tk('NOME.ROTULO')"
          :placeholder="tk('NOME.EXEMPLO')"
          :message-type="faltaONome ? 'error' : 'info'"
        />
        <p
          id="conectar-numero-nome-ajuda"
          :role="faltaONome ? 'alert' : undefined"
          class="m-0 mt-1.5 text-sm"
          :class="faltaONome ? 'text-n-ruby-9' : 'text-n-slate-11'"
        >
          {{ faltaONome ? tk('NOME.FALTA') : tk('NOME.AJUDA') }}
        </p>
      </div>

      <AvisoDaJornada
        v-if="falha === 'NAO_LIGADO'"
        data-falha="NAO_LIGADO"
        alerta
        :titulo="tk('NAO_LIGADO.TITULO')"
        :texto="
          temEmailDaEquipe
            ? tk('NAO_LIGADO.TEXTO')
            : tk('NAO_LIGADO.TEXTO_SEM_EMAIL')
        "
      >
        <template #acoes>
          <PedirAjudaAEquipe
            motivo="NAO_LIGADO"
            :numero="telefone"
            :rotulo="tk('NAO_LIGADO.BOTAO')"
            principal
          />
          <BotaoDaJornada
            data-tentar-de-novo
            secundario
            :carregando="criando"
            :rotulo="tk('NAO_LIGADO.TENTAR')"
            @click="criar"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="falha === 'SISTEMA_FORA' || falha === 'NAO_CRIOU'"
        :data-falha="falha"
        alerta
        :icone="falha === 'SISTEMA_FORA' ? 'i-lucide-cloud-off' : ''"
        :titulo="tk(`${falha}.TITULO`)"
        :texto="tk(`${falha}.TEXTO`)"
      >
        <template #acoes>
          <PedirAjudaAEquipe :motivo="falha" :numero="telefone" />
        </template>
      </AvisoDaJornada>

      <!-- Com o aviso de número repetido aberto, os botões que resolvem estão nele: o "Continuar" repetiria o mesmo erro. -->
      <div
        v-if="!emUso && falha !== 'NAO_LIGADO'"
        class="flex flex-col sm:flex-row"
      >
        <BotaoDaJornada
          data-continuar
          tipo="submit"
          seta
          :carregando="criando"
          :rotulo="tk('CONTINUAR')"
        />
      </div>
    </form>
  </MolduraDaJornada>
</template>
