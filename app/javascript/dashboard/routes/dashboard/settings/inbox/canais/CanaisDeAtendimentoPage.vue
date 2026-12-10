<script setup>
// #3614 — Configurações > Canais de atendimento: uma faixa diz em uma linha se tudo está recebendo mensagens; a grade mostra
// cada canal uma vez, com o que tem problema primeiro e ocupando a linha toda. Tudo com o que a lista de caixas já traz; ao
// abrir, a lista é pedida de novo para o estado ser o de agora.
import { computed, onMounted, ref } from 'vue';
import { useRouter } from 'vue-router';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import {
  useCanManage,
  usePermissionGranted,
} from 'dashboard/composables/useCanManage';
import { INTEGRATION_MANAGE_PERMISSION } from 'dashboard/constants/permissions';
import { useAgora } from 'dashboard/components-next/conversa-canal/useAgora';
import { normalizar } from 'dashboard/helper/normalizarTexto';
import Button from 'dashboard/components-next/button/Button.vue';
import CartaoDoCanal from './CartaoDoCanal.vue';
import ApagarCanalDialog from './ApagarCanalDialog.vue';
import {
  ESTADOS,
  comProblema,
  estadoDoCanal,
  nomeEEndereco,
} from './estadoDoCanal';

// A busca só aparece com muitos canais: com poucos, ela é ruído.
const MINIMO_PARA_BUSCAR = 9;
const CARTOES_DO_ESQUELETO = 4;

const store = useStore();
const router = useRouter();
const agora = useAgora();

const caixas = useMapGetter('inboxes/getInboxes');
const uiFlags = useMapGetter('inboxes/getUIFlags');

// Mexer nos canais (adicionar, apagar, reconectar o WhatsApp do celular): o administrador ou inbox_manage. Quem só vê
// (inbox_view) não tem botão: o cartão diz a quem pedir.
const podeMexer = useCanManage('inbox_manage');
const podeConectar = usePermissionGranted('inbox_manage');
const podeEntrar = usePermissionGranted(INTEGRATION_MANAGE_PERMISSION);

const falhou = ref(false);
const carregar = async () => {
  falhou.value = false;
  const deu = await store.dispatch('inboxes/get');
  falhou.value = deu === false;
};
onMounted(carregar);

const lista = computed(() =>
  [...(caixas.value || [])].sort((a, b) =>
    (a.name || '').localeCompare(b.name || '')
  )
);
const temCanais = computed(() => lista.value.length > 0);
// Esqueleto só quando não há nada para mostrar; com a lista já na memória, ela aparece na hora.
const carregando = computed(
  () => !temCanais.value && Boolean(uiFlags.value?.isFetching)
);
const erroDeCarga = computed(
  () => !temCanais.value && falhou.value && !carregando.value
);

// Cada canal uma vez: o que tem problema primeiro (na ordem de quem resolve), depois os que funcionam, pelo nome.
const cartoes = computed(() => {
  const problemas = comProblema(lista.value);
  const funcionando = lista.value
    .filter(caixa => estadoDoCanal(caixa) === ESTADOS.FUNCIONANDO)
    .map(caixa => ({ caixa, estado: ESTADOS.FUNCIONANDO }));
  return [...problemas, ...funcionando];
});
const contagem = computed(() => {
  const conta = estado =>
    cartoes.value.filter(item => item.estado === estado).length;
  const recebendo = conta(ESTADOS.FUNCIONANDO);
  const consertando = conta(ESTADOS.EM_CONSERTO);
  return {
    recebendo,
    consertando,
    precisam: cartoes.value.length - recebendo - consertando,
  };
});
const tudoCerto = computed(
  () => contagem.value.precisam === 0 && contagem.value.consertando === 0
);
// Quem não resolve nenhum aviso lê a quem pedir uma vez só, na faixa; quem resolve parte deles lê no cartão.
const naoResolveNada = computed(() => !podeConectar.value && !podeEntrar.value);

const termo = ref('');
const mostraBusca = computed(() => lista.value.length >= MINIMO_PARA_BUSCAR);
const filtrada = computed(() => {
  const procura = normalizar(termo.value);
  if (!mostraBusca.value || !procura) return cartoes.value;
  const soDigitos = [...procura].filter(c => c >= '0' && c <= '9').join('');
  return cartoes.value.filter(({ caixa }) => {
    const { nome, endereco } = nomeEEndereco(caixa);
    const texto = normalizar(`${nome} ${caixa.name} ${endereco}`);
    if (texto.includes(procura)) return true;
    const digitos = [...`${endereco}${caixa.name}`]
      .filter(c => c >= '0' && c <= '9')
      .join('');
    return soDigitos.length >= 3 && digitos.includes(soDigitos);
  });
});
const semResultado = computed(
  () => mostraBusca.value && termo.value.trim() && !filtrada.value.length
);

const adicionar = () => router.push({ name: 'settings_inbox_new' });
// Conta sem canal: direto ao WhatsApp do celular (QR Code), sem a escolha entre oito tipos.
const conectarWhatsapp = () =>
  router.push({
    name: 'settings_inboxes_page_channel',
    params: { sub_page: 'whatsapp_api' },
  });

const apagarRef = ref(null);
const pedirApagar = caixa => apagarRef.value?.abrir(caixa);
</script>

<template>
  <div class="w-full max-w-5xl px-4 pb-16 mx-auto sm:px-6" data-canais>
    <header
      class="flex flex-col gap-4 pt-8 pb-5 sm:flex-row sm:items-end sm:justify-between"
    >
      <div class="flex flex-col gap-1">
        <h1 class="mb-0 text-2xl font-semibold tracking-tight text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
        </h1>
        <p class="mb-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.FRASE') }}
        </p>
      </div>
      <Button
        v-if="podeMexer && temCanais"
        data-adicionar
        icon="i-ri-add-line"
        :label="$t('CANAIS_DE_ATENDIMENTO.ADICIONAR')"
        class="self-start min-h-11 sm:self-auto shrink-0"
        @click="adicionar"
      />
    </header>

    <!-- Carregando -->
    <section
      v-if="carregando"
      data-carregando
      aria-busy="true"
      class="flex flex-col gap-4"
    >
      <p class="mb-0 text-sm text-n-slate-11" role="status">
        {{ $t('CANAIS_DE_ATENDIMENTO.CARREGANDO') }}
      </p>
      <ul class="grid gap-3 mb-0 list-none ps-0 md:grid-cols-2">
        <li
          v-for="cartao in CARTOES_DO_ESQUELETO"
          :key="cartao"
          class="flex flex-col gap-4 p-4 border rounded-2xl border-n-weak bg-n-solid-1"
        >
          <span class="flex items-center gap-3">
            <span class="rounded-xl size-11 bg-n-alpha-2 animate-pulse" />
            <span class="flex flex-col flex-1 gap-2">
              <span class="w-32 h-4 rounded bg-n-alpha-2 animate-pulse" />
              <span class="w-48 h-3 rounded bg-n-alpha-2 animate-pulse" />
            </span>
          </span>
          <span
            class="w-24 h-6 rounded-full ms-14 bg-n-alpha-2 animate-pulse"
          />
        </li>
      </ul>
    </section>

    <!-- Erro ao carregar -->
    <section
      v-else-if="erroDeCarga"
      data-erro-de-carga
      class="flex flex-col items-center gap-4 px-6 py-12 text-center border rounded-2xl border-n-weak bg-n-solid-1"
    >
      <span
        class="grid rounded-xl size-11 place-items-center bg-n-amber-3 text-n-amber-11"
        aria-hidden="true"
      >
        <span class="i-ri-cloud-off-line size-6" />
      </span>
      <p class="max-w-md mb-0 text-base text-n-slate-12" role="alert">
        {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.TEXTO') }}
      </p>
      <Button
        data-carregar-de-novo
        icon="i-ri-refresh-line"
        :label="$t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.BOTAO')"
        class="min-h-11"
        @click="carregar"
      />
    </section>

    <!-- Vazio -->
    <section
      v-else-if="!temCanais"
      data-vazio
      class="flex flex-col items-center gap-4 px-6 py-12 text-center border rounded-2xl border-n-weak bg-n-solid-1"
    >
      <span
        class="grid rounded-xl size-14 place-items-center bg-[#25D366] text-white"
        aria-hidden="true"
      >
        <span class="i-ri-whatsapp-fill size-8" />
      </span>
      <p class="max-w-sm mb-0 text-base text-n-slate-12">
        {{
          podeMexer
            ? $t('CANAIS_DE_ATENDIMENTO.VAZIO.TEXTO')
            : $t('CANAIS_DE_ATENDIMENTO.VAZIO.SEM_PERMISSAO')
        }}
      </p>
      <Button
        v-if="podeMexer"
        data-ligar-whatsapp
        :label="$t('CANAIS_DE_ATENDIMENTO.VAZIO.BOTAO')"
        class="min-h-11"
        @click="conectarWhatsapp"
      />
    </section>

    <template v-else>
      <!-- A lista na tela é a da última carga: avisa que pode estar velha e dá o caminho. -->
      <div
        v-if="falhou"
        data-lista-velha
        class="flex flex-wrap items-center gap-3 px-4 py-2 mb-3 rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="i-ri-cloud-off-line size-5 shrink-0" aria-hidden="true" />
        <p class="flex-1 mb-0 text-sm min-w-48" role="alert">
          {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.LISTA_VELHA') }}
        </p>
        <Button
          data-carregar-de-novo
          icon="i-ri-refresh-line"
          :label="$t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.BOTAO')"
          size="sm"
          variant="faded"
          color="amber"
          class="min-h-11"
          @click="carregar"
        />
      </div>

      <!-- Faixa de resumo: em uma linha, se tudo está recebendo mensagens. -->
      <div
        data-resumo
        class="flex flex-wrap items-center px-4 py-3 mb-6 text-sm rounded-xl bg-n-alpha-1 text-n-slate-12 gap-x-3 gap-y-1"
      >
        <span
          v-if="contagem.recebendo"
          class="inline-flex items-center gap-2"
          data-resumo-recebendo
        >
          <span class="rounded-full size-2 bg-n-teal-9" aria-hidden="true" />
          {{
            tudoCerto
              ? $t('CANAIS_DE_ATENDIMENTO.RESUMO.TUDO_CERTO')
              : $t(
                  'CANAIS_DE_ATENDIMENTO.RESUMO.RECEBENDO',
                  { count: contagem.recebendo },
                  contagem.recebendo
                )
          }}
        </span>
        <span
          v-if="contagem.recebendo && contagem.precisam"
          class="w-px h-4 bg-n-strong"
          aria-hidden="true"
        />
        <span
          v-if="contagem.precisam"
          class="inline-flex items-center gap-2 font-medium"
          data-resumo-precisam
        >
          <span class="rounded-full size-2 bg-n-ruby-9" aria-hidden="true" />
          {{
            $t(
              'CANAIS_DE_ATENDIMENTO.RESUMO.PRECISAM',
              { count: contagem.precisam },
              contagem.precisam
            )
          }}
        </span>
        <span
          v-if="
            (contagem.recebendo || contagem.precisam) && contagem.consertando
          "
          class="w-px h-4 bg-n-strong"
          aria-hidden="true"
        />
        <span
          v-if="contagem.consertando"
          class="inline-flex items-center gap-2"
          data-resumo-consertando
        >
          <span class="rounded-full size-2 bg-n-amber-9" aria-hidden="true" />
          {{
            $t(
              'CANAIS_DE_ATENDIMENTO.RESUMO.CONSERTANDO',
              { count: contagem.consertando },
              contagem.consertando
            )
          }}
        </span>
        <p
          v-if="contagem.precisam && naoResolveNada"
          class="w-full mb-0 text-n-slate-11"
          data-sem-permissao-geral
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.RESUMO.SEM_PERMISSAO') }}
        </p>
      </div>

      <section data-seus-canais aria-labelledby="canais-seus">
        <div
          class="flex flex-col gap-3 mb-3 sm:flex-row sm:items-center sm:justify-between"
          :class="mostraBusca ? '' : 'sr-only'"
        >
          <h2
            id="canais-seus"
            class="mb-0 text-base font-semibold text-n-slate-12"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.SEUS_CANAIS') }}
          </h2>
          <label v-if="mostraBusca" class="relative sm:w-72" data-busca>
            <span class="sr-only">
              {{ $t('CANAIS_DE_ATENDIMENTO.BUSCA.ROTULO') }}
            </span>
            <span
              class="absolute -translate-y-1/2 i-ri-search-line size-4 start-3 top-1/2 text-n-slate-10"
              aria-hidden="true"
            />
            <input
              v-model="termo"
              type="search"
              :placeholder="$t('CANAIS_DE_ATENDIMENTO.BUSCA.PLACEHOLDER')"
              class="w-full !mb-0 text-sm border rounded-xl min-h-11 !ps-9 pe-3 [&::-webkit-search-cancel-button]:hidden border-n-weak bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-n-brand"
            />
          </label>
        </div>

        <div
          v-if="semResultado"
          data-sem-resultado
          class="flex flex-col items-center gap-3 px-6 py-10 text-center border rounded-2xl border-n-weak bg-n-solid-1"
        >
          <p class="mb-0 text-base text-n-slate-12">
            {{
              $t('CANAIS_DE_ATENDIMENTO.BUSCA.NADA', { termo: termo.trim() })
            }}
          </p>
          <Button
            data-limpar-busca
            variant="faded"
            color="slate"
            :label="$t('CANAIS_DE_ATENDIMENTO.BUSCA.LIMPAR')"
            class="min-h-11"
            @click="termo = ''"
          />
        </div>

        <ul v-else class="grid gap-3 mb-0 list-none ps-0 md:grid-cols-2">
          <CartaoDoCanal
            v-for="item in filtrada"
            :key="item.caixa.id"
            :caixa="item.caixa"
            :estado="item.estado"
            :pode-apagar="podeMexer"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrar"
            :aviso-no-cartao="!naoResolveNada"
            :agora="agora"
            @apagar="pedirApagar"
          />
          <li v-if="podeMexer" class="md:col-span-2">
            <button
              type="button"
              data-ligar-outro
              class="flex items-center justify-center w-full gap-3 px-4 py-5 text-sm font-medium transition-colors border border-dashed rounded-2xl min-h-11 border-n-strong text-n-slate-11 hover:border-n-brand hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="adicionar"
            >
              <span
                class="grid rounded-lg size-8 place-items-center bg-n-alpha-2"
                aria-hidden="true"
              >
                <span class="i-ri-add-line size-5" />
              </span>
              {{ $t('CANAIS_DE_ATENDIMENTO.LIGAR_OUTRO') }}
            </button>
          </li>
        </ul>
      </section>
    </template>

    <ApagarCanalDialog ref="apagarRef" />
  </div>
</template>
