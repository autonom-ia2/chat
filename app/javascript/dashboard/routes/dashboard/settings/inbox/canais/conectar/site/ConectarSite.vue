<script setup>
// #3910 — Conectar, parte 1 do chat do site: só o endereço. O nome que aparece no alto do chat vem do nome da empresa,
// com "Mudar"; cor, saudação e perguntas ficam para o "No seu site" do canal, com a prévia. "Continuar para o código" cria
// o canal e leva à parte 2 (mandar o código para quem cuida do site). O que não deixa seguir fica na tela, com o caminho:
// o e-mail no lugar do endereço vira a oferta do domínio dele, o site que já tem chat leva ao chat que existe, e quem
// ainda não tem site sai por um caminho que serve.
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import InboxesAPI from 'dashboard/api/inboxes';
import Input from 'dashboard/components-next/input/Input.vue';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { ROTAS, ehDoOficial, ehSite } from '../jornada';
import {
  lerEndereco,
  siteDoEndereco,
  vistoNoMesmoSite,
} from './enderecoDoSite';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const getAccount = useMapGetter('accounts/getAccount');
const caixas = useMapGetter('inboxes/getInboxes');

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.${chave}`, valores);

const accountId = computed(() => Number(route.params.accountId));

// 'FORMULARIO', 'SEM_SITE' (ainda não tem site) ou 'JA_TEM' (o site já tem chat nesta conta, em `existente`).
const tela = ref('FORMULARIO');
const endereco = ref('');
const tentou = ref(false);
const criando = ref(false);
// Cada falha ao criar conta: na segunda, o aviso ganha o pedido de ajuda.
const falhas = ref(0);

const nomeDaEmpresa = computed(
  () => getAccount.value(accountId.value)?.name || ''
);
const mudandoNome = ref(false);
const nome = ref('');
const nomeDoChat = computed(() =>
  mudandoNome.value ? nome.value.trim() : nomeDaEmpresa.value
);
const faltaONome = computed(
  () => tentou.value && mudandoNome.value && !nome.value.trim()
);

const lido = computed(() => lerEndereco(endereco.value));
const problema = computed(() => (tentou.value ? lido.value.problema : ''));
// O e-mail de uma empresa costuma ter o domínio do site: a tela oferece usá-lo, sem tratar como erro.
const oferta = computed(() =>
  problema.value === 'EMAIL' ? lido.value.site : ''
);
const erroDoEndereco = computed(() => {
  if (!problema.value || oferta.value) return '';
  return tk(`ENDERECO.${problema.value}`);
});

const formulario = ref(null);
const focar = async seletor => {
  await nextTick();
  const campo = formulario.value?.querySelector(seletor);
  campo?.focus();
  campo?.scrollIntoView?.({ block: 'center' });
};
const focarNoEndereco = () => focar('[data-endereco-do-site] input');

const mudarNome = async () => {
  nome.value = nomeDaEmpresa.value;
  mudandoNome.value = true;
  focar('[data-nome-do-chat] input');
};

// O chat de site desta conta com o mesmo domínio (www não conta).
const existente = ref(null);
const existenteVisto = computed(
  () => !!existente.value && vistoNoMesmoSite(existente.value)
);
const doMesmoSite = site =>
  (caixas.value || []).find(
    caixa => ehSite(caixa) && siteDoEndereco(caixa.website_url) === site
  ) || null;

const temWhatsapp = computed(() =>
  (caixas.value || []).some(
    caixa =>
      ehDoOficial(caixa) ||
      (caixa.channel_type === INBOX_TYPES.API && caixa.waha_provider)
  )
);

const ESPERA_DA_NOVA_TENTATIVA = 2000;
const esperar = ms =>
  new Promise(pronto => {
    setTimeout(pronto, ms);
  });

const paraOConectar = inboxId => ({
  name: ROTAS.CONECTAR,
  params: { accountId: route.params.accountId, inbox_id: inboxId },
});

const criar = async () => {
  if (criando.value) return;
  // Com a oferta do domínio do e-mail já na tela, Enter aceita a oferta, que é o botão principal.
  const ofertaNaTela = oferta.value;
  tentou.value = true;
  if (lido.value.problema) {
    if (!ofertaNaTela) {
      focarNoEndereco();
      return;
    }
    endereco.value = ofertaNaTela;
    criar();
    return;
  }
  if (faltaONome.value) {
    focar('[data-nome-do-chat] input');
    return;
  }
  const { site, url } = lido.value;
  existente.value = doMesmoSite(site);
  if (existente.value) {
    tela.value = 'JA_TEM';
    return;
  }

  criando.value = true;
  const daqui = route.fullPath;
  // O pedido sai igual em todas as tentativas, com o que estava escrito no toque.
  const pedido = {
    name: nomeDoChat.value || site,
    channel: { type: 'web_widget', website_url: url },
  };
  // Quem saiu desta tela não cria nada por ela, nem é puxado de volta.
  const saiu = () => route.fullPath !== daqui;
  const criarCanal = () => {
    if (saiu()) throw new Error('saiu');
    return store.dispatch('inboxes/createWebsiteChannel', pedido);
  };
  // A resposta de uma falha pode ter se perdido com o canal já criado: antes de pedir de novo, a lista é buscada outra
  // vez, e um chat do mesmo site que apareceu nela é o criado agora. Assim nunca saem dois.
  // A lista vem direto do servidor: a guardada no navegador pode ser de antes do pedido. Sem ela, não dá para saber, e
  // a falha vira o aviso, em vez de um segundo chat às cegas.
  const criadoMesmoAssim = async () => {
    const { data } = await InboxesAPI.get();
    const criado =
      (data?.payload || []).find(
        caixa => ehSite(caixa) && siteDoEndereco(caixa.website_url) === site
      ) || null;
    if (criado) {
      const jaNaLista = (caixas.value || []).some(
        caixa => caixa.id === criado.id
      );
      store.commit(
        jaNaLista ? 'inboxes/EDIT_INBOXES' : 'inboxes/ADD_INBOXES',
        criado
      );
    }
    return criado;
  };
  try {
    let caixa = falhas.value ? await criadoMesmoAssim() : null;
    if (!caixa) {
      try {
        caixa = await criarCanal();
      } catch {
        // A primeira falha quase sempre é a internet piscando: o sistema tenta mais uma vez sozinho, e só mostra o aviso
        // se não der de novo.
        // Quem saiu também tem o chat conferido (o que achar entra na lista, e o formulário de novo o encontra), mas
        // nada é criado por esta tela.
        await esperar(ESPERA_DA_NOVA_TENTATIVA);
        caixa = (await criadoMesmoAssim()) || (await criarCanal());
      }
    }
    // Quem saiu da tela enquanto o chat era criado não é puxado de volta: o chat fica na lista de canais.
    if (saiu()) return;
    // `replace`: o "voltar" do navegador não cai de novo neste formulário, que criaria outro chat.
    router.replace(paraOConectar(caixa.id));
  } catch {
    if (!saiu()) falhas.value += 1;
  } finally {
    criando.value = false;
  }
};

const voltarAoFormulario = () => {
  tela.value = 'FORMULARIO';
  existente.value = null;
  focarNoEndereco();
};

const continuarExistente = () => {
  if (existenteVisto.value) {
    router.push({
      name: 'settings_inbox_show',
      params: {
        accountId: route.params.accountId,
        inboxId: existente.value.id,
      },
    });
    return;
  }
  router.push(paraOConectar(existente.value.id));
};

const paraOsCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
const paraAEscolha = computed(() => ({
  name: 'settings_inbox_new',
  params: { accountId: route.params.accountId },
}));
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    canal="website"
    :titulo="tk('TITULO')"
    volta-para-a-escolha
  >
    <template #apoio>
      <p>{{ tk('APOIO') }}</p>
    </template>

    <section
      v-if="tela === 'SEM_SITE'"
      data-sem-site
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <div class="flex flex-col gap-1.5">
        <h2 class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12">
          {{ tk('SEM_SITE.TITULO') }}
        </h2>
        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{
            temWhatsapp
              ? tk('SEM_SITE.TEXTO_COM_WHATSAPP')
              : tk('SEM_SITE.TEXTO')
          }}
        </p>
      </div>
      <div class="flex flex-col gap-3 sm:flex-row sm:items-center">
        <BotaoDaJornada
          v-if="temWhatsapp"
          data-voltar-aos-canais
          :para="paraOsCanais"
          :rotulo="tk('SEM_SITE.VOLTAR')"
        />
        <BotaoDaJornada
          v-else
          data-conectar-whatsapp
          seta
          :para="paraAEscolha"
          :rotulo="tk('SEM_SITE.CONECTAR_WHATSAPP')"
        />
        <button
          type="button"
          data-tenho-site
          class="self-start px-1 text-base font-semibold underline rounded-lg min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="voltarAoFormulario"
        >
          {{ tk('SEM_SITE.TENHO_SITE') }}
        </button>
      </div>
    </section>

    <section
      v-else-if="tela === 'JA_TEM' && existente"
      data-ja-tem
      :data-visto="existenteVisto"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <div class="flex flex-col gap-1.5">
        <h2
          class="m-0 text-2xl font-semibold tracking-tight break-words text-n-slate-12"
        >
          {{
            existenteVisto
              ? tk('JA_TEM.TITULO_VISTO', { site: lido.site })
              : tk('JA_TEM.TITULO', { site: lido.site })
          }}
        </h2>
        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{ existenteVisto ? tk('JA_TEM.TEXTO_VISTO') : tk('JA_TEM.TEXTO') }}
        </p>
      </div>
      <div class="flex flex-col gap-3 sm:flex-row sm:items-center">
        <BotaoDaJornada
          data-continuar-existente
          seta
          :rotulo="existenteVisto ? tk('JA_TEM.ABRIR') : tk('JA_TEM.CONTINUAR')"
          @click="continuarExistente"
        />
        <button
          type="button"
          data-usar-outro
          class="self-start px-1 text-base font-semibold underline rounded-lg min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="voltarAoFormulario"
        >
          {{ tk('JA_TEM.OUTRO') }}
        </button>
      </div>
    </section>

    <form
      v-else
      ref="formulario"
      data-conectar-site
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

      <div class="flex flex-col gap-3 max-w-xl">
        <div data-endereco-do-site>
          <Input
            id="conectar-site-endereco"
            v-model="endereco"
            custom-input-class="!h-11"
            :label="tk('ENDERECO.ROTULO')"
            :placeholder="tk('ENDERECO.EXEMPLO')"
            :message-type="erroDoEndereco ? 'error' : 'info'"
            :aria-invalid="erroDoEndereco ? 'true' : undefined"
            aria-describedby="conectar-site-endereco-ajuda"
            autocomplete="url"
            inputmode="url"
          />
          <p
            id="conectar-site-endereco-ajuda"
            data-ajuda-do-endereco
            :role="erroDoEndereco || oferta ? 'alert' : undefined"
            class="flex items-start gap-1.5 m-0 mt-1.5 text-sm"
            :class="
              erroDoEndereco
                ? 'text-n-ruby-11'
                : oferta
                  ? 'text-base text-n-slate-12'
                  : 'text-n-slate-11'
            "
          >
            <span
              v-if="erroDoEndereco || oferta"
              class="i-lucide-info size-4 shrink-0 mt-0.5"
              aria-hidden="true"
            />
            <span>
              {{
                erroDoEndereco ||
                (oferta
                  ? tk('ENDERECO.EMAIL', { site: oferta })
                  : tk('ENDERECO.AJUDA'))
              }}
            </span>
          </p>
        </div>
        <div v-if="oferta" class="flex">
          <!-- Envia o formulário: o Enter aceita a oferta mesmo com o campo do nome aberto. -->
          <BotaoDaJornada
            data-usar-oferta
            tipo="submit"
            :carregando="criando"
            :rotulo="tk('ENDERECO.USAR', { site: oferta })"
          />
        </div>

        <div v-if="mudandoNome" data-nome-do-chat>
          <Input
            id="conectar-site-nome"
            v-model="nome"
            custom-input-class="!h-11"
            :label="tk('NOME.ROTULO')"
            :message-type="faltaONome ? 'error' : 'info'"
            aria-describedby="conectar-site-nome-ajuda"
          />
          <p
            id="conectar-site-nome-ajuda"
            :role="faltaONome ? 'alert' : undefined"
            class="m-0 mt-1.5 text-sm"
            :class="faltaONome ? 'text-n-ruby-11' : 'text-n-slate-11'"
          >
            {{ faltaONome ? tk('NOME.FALTA') : tk('NOME.AJUDA') }}
          </p>
        </div>
        <p
          v-else
          data-linha-do-nome
          class="flex flex-wrap items-center m-0 text-base gap-x-1.5 text-n-slate-11"
        >
          <span>{{ tk('NOME.LINHA') }}</span>
          <b class="font-semibold break-words text-n-slate-12">
            {{ nomeDaEmpresa }}
          </b>
          <span aria-hidden="true">{{
            $t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.SEPARADOR')
          }}</span>
          <button
            type="button"
            data-mudar-nome
            class="px-1 font-semibold underline rounded-lg min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="mudarNome"
          >
            {{ tk('NOME.MUDAR') }}
          </button>
        </p>
      </div>

      <AvisoDaJornada
        v-if="falhas"
        data-nao-criou
        alerta
        icone="i-lucide-cloud-off"
        :titulo="tk('NAO_CRIOU.TITULO')"
        :texto="
          falhas > 1 ? tk('NAO_CRIOU.TEXTO_DE_NOVO') : tk('NAO_CRIOU.TEXTO')
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-tentar-de-novo
            :carregando="criando"
            :rotulo="tk('NAO_CRIOU.TENTAR')"
            @click="criar"
          />
          <PedirAjudaAEquipe
            v-if="falhas > 1"
            motivo="NAO_CRIOU"
            prefixo="CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.AJUDA"
            :linhas="[tk('AJUDA.SITE', { site: lido.site || endereco })]"
          />
        </template>
      </AvisoDaJornada>

      <!-- Com o aviso de falha aberto, o "Tentar de novo" dele é o botão: o "Continuar" repetiria o mesmo pedido. -->
      <div
        v-if="!falhas"
        class="flex flex-col gap-3 sm:flex-row sm:items-center"
      >
        <BotaoDaJornada
          v-if="!oferta"
          data-continuar
          tipo="submit"
          seta
          :carregando="criando"
          :rotulo="tk('CONTINUAR')"
        />
        <button
          type="button"
          data-ainda-nao-tenho-site
          class="self-start px-1 text-base font-semibold underline rounded-lg min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="tela = 'SEM_SITE'"
        >
          {{ tk('SEM_SITE.BOTAO') }}
        </button>
      </div>
    </form>
  </MolduraDaJornada>
</template>
