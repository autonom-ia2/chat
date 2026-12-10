<script setup>
// #3614 — Configurações > Canais de atendimento: primeiro o que precisa da pessoa, depois os canais com o estado de cada um.
// Tudo com o que a lista de caixas já traz; ao abrir, a lista é pedida de novo para o estado ser o de agora.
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
import CartaoDeAtencao from './CartaoDeAtencao.vue';
import LinhaDoCanal from './LinhaDoCanal.vue';
import ApagarCanalDialog from './ApagarCanalDialog.vue';
import {
  ESTADOS,
  comProblema,
  estadoDoCanal,
  nomeEEndereco,
} from './estadoDoCanal';

// A busca só aparece com muitos canais: com poucos, ela é ruído.
const MINIMO_PARA_BUSCAR = 9;
const LINHAS_DO_ESQUELETO = 3;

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

const problemas = computed(() =>
  comProblema(lista.value).map(({ caixa, estado }) => ({
    caixa,
    estado,
    nome: nomeEEndereco(caixa).nome,
  }))
);

// O que pede a pessoa fica em "Precisa da sua atenção"; o que está em conserto é nosso e vai para "Estamos cuidando".
const precisam = computed(() =>
  problemas.value.filter(({ estado }) => estado !== ESTADOS.EM_CONSERTO)
);
const cuidando = computed(() =>
  problemas.value.filter(({ estado }) => estado === ESTADOS.EM_CONSERTO)
);

const termo = ref('');
const mostraBusca = computed(() => lista.value.length >= MINIMO_PARA_BUSCAR);
const filtrada = computed(() => {
  const procura = normalizar(termo.value);
  if (!mostraBusca.value || !procura) return lista.value;
  const soDigitos = [...procura].filter(c => c >= '0' && c <= '9').join('');
  return lista.value.filter(caixa => {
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
  <div class="w-full max-w-3xl px-4 pb-16 mx-auto sm:px-6" data-canais>
    <header
      class="flex flex-col gap-4 pt-8 pb-6 sm:flex-row sm:items-end sm:justify-between"
    >
      <div class="flex flex-col gap-1">
        <h1 class="mb-0 text-2xl font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
        </h1>
        <p class="mb-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.FRASE') }}
        </p>
      </div>
      <Button
        v-if="podeMexer && temCanais"
        data-adicionar
        icon="i-lucide-plus"
        :label="$t('CANAIS_DE_ATENDIMENTO.ADICIONAR')"
        :variant="precisam.length ? 'faded' : 'solid'"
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
      <ul
        class="flex flex-col mb-0 border divide-y list-none ps-0 rounded-2xl border-n-weak divide-n-weak bg-n-solid-1"
      >
        <li
          v-for="linha in LINHAS_DO_ESQUELETO"
          :key="linha"
          class="flex items-center gap-4 px-4 py-3 min-h-[4.5rem]"
        >
          <span class="rounded-xl size-11 bg-n-alpha-2 animate-pulse" />
          <span class="flex flex-col flex-1 gap-2">
            <span class="w-40 h-4 rounded bg-n-alpha-2 animate-pulse" />
            <span class="h-3 rounded w-60 bg-n-alpha-2 animate-pulse" />
          </span>
          <span class="w-24 h-6 rounded-full bg-n-alpha-2 animate-pulse" />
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
        class="grid rounded-full size-12 place-items-center bg-n-amber-3 text-n-amber-11"
        aria-hidden="true"
      >
        <span class="i-lucide-cloud-off size-6" />
      </span>
      <p class="max-w-sm mb-0 text-base text-n-slate-12" role="alert">
        {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.TEXTO') }}
      </p>
      <Button
        data-carregar-de-novo
        icon="i-lucide-refresh-cw"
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
        class="grid rounded-2xl size-14 place-items-center bg-n-teal-3 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-woot-whatsapp size-7" />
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
        class="flex flex-wrap items-center gap-3 px-4 py-3 mb-6 rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="i-lucide-cloud-off size-5 shrink-0" aria-hidden="true" />
        <p class="flex-1 mb-0 text-sm min-w-48" role="alert">
          {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.LISTA_VELHA') }}
        </p>
        <Button
          data-carregar-de-novo
          icon="i-lucide-refresh-cw"
          :label="$t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.BOTAO')"
          size="sm"
          variant="faded"
          color="amber"
          class="min-h-11"
          @click="carregar"
        />
      </div>
      <section
        v-if="precisam.length"
        data-precisa-atencao
        aria-labelledby="canais-atencao"
        class="flex flex-col gap-3 mb-8"
      >
        <h2
          id="canais-atencao"
          class="flex items-center gap-2 mb-0 text-base font-semibold text-n-slate-12"
        >
          <span
            class="i-lucide-triangle-alert size-5 text-n-ruby-11"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.ATENCAO.TITULO') }}
        </h2>
        <ul class="flex flex-col gap-3 mb-0 list-none ps-0">
          <CartaoDeAtencao
            v-for="item in precisam"
            :key="item.caixa.id"
            :caixa="item.caixa"
            :estado="item.estado"
            :nome="item.nome"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrar"
            :agora="agora"
          />
        </ul>
      </section>

      <section
        v-if="cuidando.length"
        data-cuidando
        aria-labelledby="canais-cuidando"
        class="flex flex-col gap-3 mb-8"
      >
        <h2
          id="canais-cuidando"
          class="flex items-center gap-2 mb-0 text-base font-semibold text-n-slate-12"
        >
          <span
            class="i-lucide-wrench size-5 text-n-amber-11"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.CUIDANDO.TITULO') }}
        </h2>
        <ul class="flex flex-col gap-3 mb-0 list-none ps-0">
          <CartaoDeAtencao
            v-for="item in cuidando"
            :key="item.caixa.id"
            :caixa="item.caixa"
            :estado="item.estado"
            :nome="item.nome"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrar"
            :agora="agora"
          />
        </ul>
      </section>

      <section
        data-seus-canais
        aria-labelledby="canais-seus"
        class="flex flex-col gap-3"
      >
        <div
          class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between"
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
              class="absolute -translate-y-1/2 i-lucide-search size-4 start-3 top-1/2 text-n-slate-10"
              aria-hidden="true"
            />
            <input
              v-model="termo"
              type="search"
              :placeholder="$t('CANAIS_DE_ATENDIMENTO.BUSCA.PLACEHOLDER')"
              class="w-full !mb-0 text-sm border rounded-lg min-h-11 !ps-9 pe-3 [&::-webkit-search-cancel-button]:hidden border-n-weak bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-n-brand"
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
            slate
            faded
            :label="$t('CANAIS_DE_ATENDIMENTO.BUSCA.LIMPAR')"
            class="min-h-11"
            @click="termo = ''"
          />
        </div>
        <ul
          v-else
          class="flex flex-col mb-0 border divide-y list-none ps-0 rounded-2xl border-n-weak divide-n-weak bg-n-solid-1"
        >
          <LinhaDoCanal
            v-for="caixa in filtrada"
            :key="caixa.id"
            :caixa="caixa"
            :estado="estadoDoCanal(caixa)"
            :pode-apagar="podeMexer"
            @apagar="pedirApagar"
          />
        </ul>
      </section>
    </template>

    <ApagarCanalDialog ref="apagarRef" />
  </div>
</template>
