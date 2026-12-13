<script setup>
// #3793 PR 5 — o guia da chave do Google, um passo por tela: criar o projeto, ligar o Gmail e a agenda, dar nome ao app,
// criar a chave e colar aqui. No Gmail pessoal (@gmail.com) o caminho muda: tudo com a conta do próprio Gmail, público
// Externo e publicado (Em teste, o Google só deixa entrar a lista de teste, e o acesso dela vence em 7 dias). Os erros que o Google devolve no login (?passo=ge…) caem aqui, cada um com o conserto. Os nomes dos botões
// dos consoles seguem o esboço e ainda serão conferidos na conta de teste (#3793). A chave salva e nunca usada passa
// pela conferida (gc) antes do login; a chave em teste no Google (403, ge8) leva a criar a chave da empresa.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import Input from 'dashboard/components-next/input/Input.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import AvisoDaTroca from './AvisoDaTroca.vue';
import BotaoDeEntrar from './BotaoDeEntrar.vue';
import ConferirAChave from './ConferirAChave.vue';
import PassoDoGuia from './PassoDoGuia.vue';
import PedidoPronto from './PedidoPronto.vue';
import EscolhaDeQuem from './EscolhaDeQuem.vue';
import ListaDoPasso from './ListaDoPasso.vue';
import { useContextoDoEmail } from './contexto';
import {
  ADMIN_DO_GOOGLE,
  PASSOS_DO_GOOGLE,
  dominioDo,
  linkDoGoogle,
  pareceIdDoGoogle,
} from './emailDaJornada';

const props = defineProps({
  passo: { type: String, required: true },
});

const { t } = useI18n();
const ctx = useContextoDoEmail();
const pessoal = computed(() => ctx.gmailPessoal.value);
const email = computed(() => ctx.email.value);
const valores = computed(() => ({
  app: ctx.app.value,
  marca: ctx.marca.value,
  email: email.value,
  dominio: dominioDo(email.value),
}));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tg = (chave, extra = {}) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CONECTAR_EMAIL.${chave}`, { ...valores.value, ...extra });
const link = qual => linkDoGoogle(qual, email.value, pessoal.value);
const rotulo = computed(() => t('CONECTAR_EMAIL.GUIA.CHAVE_DO_GOOGLE'));
const semPermissao = computed(() => ctx.chave.value.estado === 'sem_permissao');

// Os passos com número (1 a 5): "Chave do Google · 2 de 5".
const indice = computed(() => PASSOS_DO_GOOGLE.indexOf(props.passo));
const ir = destino => ctx.ir(destino);
const anterior = () =>
  ir(indice.value > 0 ? PASSOS_DO_GOOGLE[indice.value - 1] : 'g0');
const proximo = () => ir(PASSOS_DO_GOOGLE[indice.value + 1] || 'g6');

const itensDoPasso = computed(() => {
  const p = pessoal.value;
  const callback = ctx.chave.value.callback;
  switch (props.passo) {
    case 'g1':
      return p
        ? [
            {
              texto: tg('G1.A_PESSOAL'),
              link: { href: link('projeto'), rotulo: tg('G1.ABRIR') },
            },
            { texto: tg('G1.A_PESSOAL_OUTRO') },
            { texto: tg('G1.B') },
            { texto: tg('G1.C_PESSOAL') },
          ]
        : [
            {
              texto: tg('G1.A'),
              link: { href: link('projeto'), rotulo: tg('G1.ABRIR') },
            },
            { texto: tg('G1.B') },
            { texto: tg('G1.C') },
          ];
    case 'g2':
      return [
        {
          texto: tg('G2.A'),
          link: { href: link('gmail'), rotulo: tg('G2.ABRIR_GMAIL') },
        },
        {
          texto: tg('G2.B'),
          link: { href: link('agenda'), rotulo: tg('G2.ABRIR_AGENDA') },
        },
      ];
    case 'g3':
      return [
        {
          texto: tg('G3.A'),
          link: { href: link('app'), rotulo: tg('G3.ABRIR') },
        },
        { texto: tg(p ? 'G3.B_PESSOAL' : 'G3.B') },
        { texto: tg(p ? 'G3.C_PESSOAL' : 'G3.C') },
        { texto: tg(p ? 'G3.D_PESSOAL' : 'G3.D') },
        { texto: tg('G3.E') },
        // Gmail pessoal: o público Externo nasce Em teste e só deixa entrar a lista de teste (o acesso dela vence em
        // 7 dias). Publicar é o que deixa a chave valer de vez (#3793).
        ...(p
          ? [
              {
                texto: tg('G3.F_PESSOAL'),
                link: { href: link('publico'), rotulo: tg('GC.ABRIR_PUBLICO') },
              },
            ]
          : []),
      ];
    case 'g4':
      return [
        {
          texto: tg('G4.A'),
          link: { href: link('criarChave'), rotulo: tg('G4.ABRIR') },
        },
        { texto: tg('G4.B'), copiar: callback },
        { texto: tg('G4.C') },
      ];
    case 'ge2':
      return [
        {
          texto: tg('GE2.A'),
          link: { href: link('chaves'), rotulo: tg('G5.ABRIR_CHAVE') },
        },
        { texto: tg('GE2.B'), copiar: callback },
      ];
    case 'gc':
      return [
        {
          texto: tg(p ? 'GC.A_PESSOAL' : 'GC.A'),
          link: { href: link('chaves'), rotulo: tg('GC.ABRIR') },
          copiar: ctx.chave.value.clientId,
        },
        {
          texto: tg(p ? 'GC.B_PESSOAL' : 'GC.B'),
          link: { href: link('publico'), rotulo: tg('GC.ABRIR_PUBLICO') },
        },
        { texto: tg(p ? 'GC.C_PESSOAL' : 'GC.C') },
      ];
    case 'ge8':
      return [
        {
          texto: tg(p ? 'GE8.A_PESSOAL' : 'GE8.A'),
          link: { href: link('publico'), rotulo: tg('GC.ABRIR_PUBLICO') },
        },
        { texto: tg(p ? 'GE8.B_PESSOAL' : 'GE8.B') },
      ];
    case 'ge6':
      return [
        {
          texto: tg('GE6.A'),
          link: { href: ADMIN_DO_GOOGLE, rotulo: tg('GE6.ABRIR') },
        },
        { texto: tg('GE6.B') },
      ];
    default:
      return [];
  }
});
const tituloDoPasso = computed(() => {
  const p = pessoal.value;
  return {
    g1: tg('G1.TITULO'),
    g2: tg('G2.TITULO'),
    g3: tg(p ? 'G3.TITULO_PESSOAL' : 'G3.TITULO'),
    g4: tg('G4.TITULO'),
    g5: tg('G5.TITULO'),
    ge1: tg('G5.TITULO'),
  }[props.passo];
});
const resumo = computed(() =>
  [1, 2, 3, 4, 5].map(n =>
    tg(`G0.${pessoal.value ? 'RESUMO_PESSOAL' : 'RESUMO'}.P${n}`)
  )
);

// Colar a chave (passo 5). O Google não diz na hora se ela está certa: se estiver errada, a volta do login diz.
const clientId = ref(ctx.chave.value.clientId || '');
// No F5, a chave chega depois: o ID salvo entra no campo vazio (e o aviso da troca só aparece com outro ID).
watch(
  () => ctx.chave.value.clientId,
  salvo => {
    if (!clientId.value) clientId.value = salvo || '';
  }
);
const clientSecret = ref('');
const tentou = ref(false);
const salvando = ref(false);
// '' | 'sem_permissao' | 'falhou'
const naoSalvou = ref('');
const idErrado = computed(
  () =>
    tentou.value &&
    clientId.value.trim() !== '' &&
    !pareceIdDoGoogle(clientId.value)
);
const falta = computed(
  () => tentou.value && (!clientId.value.trim() || !clientSecret.value.trim())
);
// Colar outro ID quando a chave atual já conectou e-mails é trocar a chave: o botão diz isso.
const trocando = computed(
  () =>
    !!ctx.chave.value.configurada &&
    ctx.chave.value.caixas > 0 &&
    !!clientId.value.trim() &&
    clientId.value.trim() !== ctx.chave.value.clientId
);
const salvar = async () => {
  tentou.value = true;
  if (salvando.value || falta.value || idErrado.value) return;
  salvando.value = true;
  naoSalvou.value = '';
  try {
    await EmailOauthAppAPI.update('google', {
      clientId: clientId.value.trim(),
      clientSecret: clientSecret.value.trim(),
    });
    ctx.salvouAChave({ clientId: clientId.value.trim() });
    ir('g6');
  } catch (error) {
    naoSalvou.value =
      error?.response?.status === 403 ? 'sem_permissao' : 'falhou';
  } finally {
    salvando.value = false;
  }
};

// A liberação do Workspace (ge6): quem administra é a própria pessoa ou outra.
const quem = ref('');
const pedido = computed(() => tg('GE6.PEDIDO'));
</script>

<template>
  <!-- Sem acesso às integrações, ninguém cria a chave daqui: a tela diz a quem pedir. -->
  <AvisoDaJornada
    v-if="semPermissao && ['g0', 'g5', 'ge1', 'gc'].includes(passo)"
    data-sem-permissao
    alerta
    :titulo="$t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TITULO')"
    :texto="
      $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TEXTO', {
        doProvedor: $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DO_GOOGLE'),
        quem: ctx.quemAdministra.value,
      })
    "
  >
    <template #acoes>
      <AjudaDoEmail motivo="CHAVE" :email="email" :passo="rotulo" />
    </template>
  </AvisoDaJornada>

  <PassoDoGuia
    v-else-if="passo === 'g0'"
    :rotulo="rotulo"
    :titulo="tg(pessoal ? 'G0.TITULO_PESSOAL' : 'G0.TITULO')"
    :texto="tg(pessoal ? 'G0.TEXTO_PESSOAL' : 'G0.TEXTO')"
    :itens="resumo.map(texto => ({ texto }))"
    marcadores
    :feito="$t('CONECTAR_EMAIL.GUIA.COMECAR')"
    :email="email"
    @feito="ir('g1')"
  >
    <template #antes>
      <AvisoDaTroca />
    </template>
    <template #rodape>
      <p
        class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
      >
        <span class="inline-flex items-center gap-2">
          <span class="i-lucide-sparkles size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONECTAR_EMAIL.GUIA.COM_IA') }}
        </span>
        <button
          type="button"
          data-com-ia
          class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="ir('x0')"
        >
          {{ $t('CONECTAR_EMAIL.GUIA.COM_IA_LINK') }}
        </button>
      </p>
    </template>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="['g1', 'g2', 'g3', 'g4'].includes(passo)"
    :rotulo="rotulo"
    :n="indice + 1"
    :total="PASSOS_DO_GOOGLE.length"
    :titulo="tituloDoPasso"
    :itens="itensDoPasso"
    :feito="$t('CONECTAR_EMAIL.GUIA.FEITO')"
    anterior
    :email="email"
    @feito="proximo"
    @anterior="anterior"
  >
    <AvisoDaJornada
      v-if="passo === 'g3' && pessoal"
      tom="azul"
      icone="i-lucide-user-round-check"
      :titulo="tg('G3.CONTINUE_COM')"
    >
      <template #acoes>
        <BotaoDaJornada
          secundario
          :rotulo="tg('G3.VOLTAR_AO_1')"
          @click="ir('g1')"
        />
      </template>
    </AvisoDaJornada>
    <p
      v-if="passo === 'g1' && !pessoal"
      class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
    >
      {{ tg('G1.NAO_DEIXOU') }}
      <button
        type="button"
        data-nao-deixou
        class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="ir('ge4')"
      >
        {{ tg('G1.VER_O_QUE_FAZER') }}
      </button>
    </p>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'g5' || passo === 'ge1'"
    :rotulo="rotulo"
    :n="5"
    :total="PASSOS_DO_GOOGLE.length"
    :titulo="tituloDoPasso"
    :texto="tg('G5.TEXTO')"
    anterior
    motivo-da-ajuda="CHAVE"
    :email="email"
    @anterior="ir('g4')"
  >
    <AvisoDaJornada
      v-if="passo === 'ge1'"
      data-ge1
      alerta
      tom="rubi"
      :titulo="tg('GE1.ERRO')"
    >
      <ul
        class="flex flex-col gap-1.5 p-0 m-0 list-none text-base text-n-slate-12"
      >
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ tg('GE1.CONFIRA_1') }}</span>
        </li>
        <li class="flex gap-2">
          <span
            class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
            aria-hidden="true"
          /><span>{{ tg('GE1.CONFIRA_2') }}</span>
        </li>
      </ul>
    </AvisoDaJornada>
    <AvisoDaTroca :client-id="clientId" />
    <form
      novalidate
      class="flex flex-col gap-4"
      data-colar-chave
      @submit.prevent="salvar"
    >
      <Input
        v-model="clientId"
        data-campo="client-id"
        custom-input-class="!h-12 !text-base font-mono"
        wrap-message
        class="[&>p]:!text-sm"
        :label="tg('G5.ID')"
        :message="idErrado ? tg('G5.ID_ERRADO') : tg('G5.ID_DICA')"
        :message-type="idErrado ? 'error' : 'info'"
      />
      <Input
        v-model="clientSecret"
        data-campo="client-secret"
        type="password"
        custom-input-class="!h-12 !text-base font-mono"
        wrap-message
        class="[&>p]:!text-sm"
        :label="tg('G5.SEGREDO')"
        :message="tg('G5.SEGREDO_DICA')"
      />
      <p
        v-if="falta"
        role="alert"
        class="m-0 text-base font-semibold text-n-ruby-11"
      >
        {{ tg('G5.FALTA') }}
      </p>
      <AvisoDaJornada
        v-if="naoSalvou === 'sem_permissao'"
        alerta
        :titulo="$t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TITULO')"
        :texto="
          $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.TEXTO', {
            doProvedor: $t('CONECTAR_EMAIL.GUIA.SEM_PERMISSAO.DO_GOOGLE'),
            quem: ctx.quemAdministra.value,
          })
        "
      />
      <AvisoDaJornada
        v-else-if="naoSalvou"
        alerta
        :titulo="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TITULO')"
        :texto="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TEXTO')"
      />
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-salvar-chave
          tipo="submit"
          seta
          :carregando="salvando"
          :rotulo="trocando ? tg('CONFERIR.TROCAR_SALVAR') : tg('G5.SALVAR')"
        />
      </div>
      <div v-if="trocando">
        <button
          type="button"
          data-manter-chave
          class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="ir('')"
        >
          {{ tg('CONFERIR.MANTER') }}
        </button>
      </div>
    </form>
    <div class="flex flex-col gap-2 p-4 rounded-2xl bg-n-alpha-1">
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ tg('G5.FECHOU') }}
      </p>
      <p class="m-0 text-base text-n-slate-11">{{ tg('G5.FECHOU_TEXTO') }}</p>
      <a
        :href="link('chaves')"
        target="_blank"
        rel="noopener noreferrer"
        class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        {{ tg('G5.ABRIR_CHAVE') }}
        <span class="i-lucide-external-link size-4" aria-hidden="true" />
      </a>
    </div>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'g6'"
    :rotulo="rotulo"
    :no-computador="false"
    :titulo="tg('G6.TITULO')"
    :texto="tg('G6.TEXTO')"
    :email="email"
    motivo-da-ajuda="LOGIN"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
  >
    <AvisoDaJornada
      v-if="pessoal"
      data-aviso-nao-verificado
      tom="azul"
      icone="i-lucide-shield-question"
      :titulo="tg('GE3.TITULO')"
      :texto="tg('GE3.TEXTO')"
    />
    <p class="m-0 text-base font-semibold break-words text-n-slate-12">
      {{ tg('G6.ENTRE_COM') }}
    </p>
    <BotaoDeEntrar />
  </PassoDoGuia>

  <ConferirAChave
    v-else-if="passo === 'gc' && ctx.chave.value.configurada"
    :rotulo="rotulo"
    :itens="itensDoPasso"
  />

  <PassoDoGuia
    v-else-if="passo === 'ge8'"
    :rotulo="rotulo"
    :titulo="tg('GE8.TITULO')"
    :texto="tg('GE8.TEXTO')"
    :email="email"
    :no-computador="!semPermissao || pessoal"
    motivo-da-ajuda="CHAVE"
  >
    <!-- Sem acesso às integrações: o pedido pronto para quem administra. -->
    <div
      v-if="semPermissao && !pessoal"
      data-caminho-principal
      data-pedir-a-chave
      class="flex flex-col gap-3"
    >
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE8.PEDIR') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ tg('GE8.PEDIR_TEXTO', { quem: ctx.quemAdministra.value }) }}
        </p>
      </div>
      <PedidoPronto :texto="tg('GE8.PEDIDO')" />
    </div>
    <!-- Gmail pessoal: a chave é de quem tem o Gmail, e o conserto é publicá-la (Em teste só deixa entrar a lista). Publicar
         não depende de permissão no painel: quem não lê a chave também vê os passos. -->
    <div
      v-else-if="pessoal"
      data-caminho-principal
      data-publicar-chave
      class="flex flex-col gap-4"
    >
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE8.CAMINHO_PESSOAL') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ tg('GE8.CAMINHO_TEXTO_PESSOAL') }}
        </p>
      </div>
      <ListaDoPasso :itens="itensDoPasso" />
      <AvisoDaJornada
        tom="azul"
        icone="i-lucide-shield-question"
        :titulo="tg('GE3.TITULO')"
        :texto="tg('GE8.AVISO_TEXTO_PESSOAL')"
      />
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ tg('GE8.DEPOIS') }}
      </p>
      <BotaoDeEntrar :rotulo="$t('CONECTAR_EMAIL.LOGIN.ENTRAR_DE_NOVO')" />
    </div>
    <!-- Google Workspace: a chave da empresa nasce Interno. -->
    <div v-else data-caminho-principal class="flex flex-col gap-3">
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE8.CAMINHO') }}
        </p>
        <p class="m-0 text-base text-n-slate-11">
          {{ tg('GE8.CAMINHO_TEXTO') }}
        </p>
      </div>
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-criar-chave
          seta
          icone="i-lucide-key-round"
          :rotulo="$t('CONECTAR_EMAIL.CONFERIR.CRIAR')"
          @click="ir('g0')"
        />
      </div>
    </div>

    <div
      v-if="pessoal && !semPermissao"
      class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1"
    >
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ tg('GE8.NOVA_PESSOAL') }}
      </p>
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-criar-chave
          secundario
          seta
          icone="i-lucide-key-round"
          :rotulo="$t('CONECTAR_EMAIL.CONFERIR.CRIAR_PESSOAL')"
          @click="ir('g0')"
        />
      </div>
    </div>
    <!-- Gmail pessoal sem acesso às integrações: a chave nova nasce com o Gmail da pessoa, mas salvar pede quem administra. -->
    <details
      v-else-if="pessoal && semPermissao"
      data-pedir-a-chave
      class="group rounded-2xl ring-1 ring-inset ring-n-weak"
    >
      <summary
        class="flex items-center justify-between gap-3 px-4 text-base font-semibold list-none cursor-pointer min-h-12 rounded-2xl text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
      >
        {{ tg('GE8.NOVA_PESSOAL') }}
        <span
          class="i-lucide-chevron-down size-5 shrink-0 transition group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>
      <div class="flex flex-col gap-3 px-4 pt-2 pb-4">
        <p class="m-0 text-base text-n-slate-11">
          {{
            tg('GE8.PEDIR_TEXTO_PESSOAL', { quem: ctx.quemAdministra.value })
          }}
        </p>
        <PedidoPronto :texto="tg('GE8.PEDIDO_PESSOAL')" />
      </div>
    </details>
    <!-- O conserto pelo console, recolhido: é para quem cuida da chave. -->
    <details
      v-else
      data-arrumar-no-console
      class="group rounded-2xl ring-1 ring-inset ring-n-weak"
    >
      <summary
        class="flex items-center justify-between gap-3 px-4 text-base font-semibold list-none cursor-pointer min-h-12 rounded-2xl text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
      >
        {{ tg('GE8.NO_CONSOLE') }}
        <span
          class="i-lucide-chevron-down size-5 shrink-0 transition group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>
      <div class="flex flex-col gap-4 px-4 pt-2 pb-4">
        <ListaDoPasso :itens="itensDoPasso" />
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE8.DEPOIS') }}
        </p>
        <BotaoDeEntrar
          secundario
          :rotulo="$t('CONECTAR_EMAIL.LOGIN.ENTRAR_DE_NOVO')"
        />
      </div>
    </details>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'ge2'"
    :rotulo="rotulo"
    :titulo="tg('GE2.TITULO')"
    :texto="tg('GE2.TEXTO')"
    :itens="itensDoPasso"
    :email="email"
    motivo-da-ajuda="LOGIN"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
  >
    <p class="m-0 text-base font-semibold text-n-slate-12">
      {{ tg('GE2.SALVOU') }}
    </p>
    <BotaoDeEntrar />
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'ge4' || passo === 'ge5'"
    :rotulo="rotulo"
    :titulo="tg(passo === 'ge4' ? 'GE4.TITULO' : 'GE5.TITULO')"
    :texto="tg(passo === 'ge4' ? 'GE4.TEXTO' : 'GE5.TEXTO')"
    :email="email"
    sem-ajuda
  >
    <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
      <BotaoDaJornada
        v-if="passo === 'ge5'"
        seta
        :rotulo="tg('GE5.CRIAR')"
        @click="ir('g1')"
      />
      <AjudaDoEmail
        :principal="passo === 'ge4'"
        motivo="CHAVE"
        :email="email"
        :passo="tg(passo === 'ge4' ? 'GE4.TITULO' : 'GE5.TITULO')"
        :erro="String($route.query.erro || '')"
      />
    </div>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'ge6'"
    :rotulo="rotulo"
    :titulo="tg('GE6.TITULO')"
    :texto="tg('GE6.TEXTO')"
    :itens="quem === 'eu' ? itensDoPasso : []"
    :email="email"
    motivo-da-ajuda="LOGIN"
  >
    <template #antes>
      <EscolhaDeQuem
        v-model="quem"
        :pergunta="tg('GE6.QUEM')"
        :opcoes="[
          {
            valor: 'eu',
            titulo: tg('GE6.SOU_EU'),
            texto: tg('GE6.SOU_EU_TEXTO'),
          },
          {
            valor: 'outra',
            titulo: tg('GE6.OUTRA'),
            texto: tg('GE6.OUTRA_TEXTO'),
          },
        ]"
      />
    </template>
    <template #rodape>
      <template v-if="quem === 'eu'">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE6.SALVOU') }}
        </p>
        <BotaoDeEntrar />
      </template>
      <template v-else-if="quem === 'outra'">
        <PedidoPronto :texto="pedido" />
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ tg('GE6.DEPOIS') }}
        </p>
        <BotaoDeEntrar />
      </template>
    </template>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'ge7'"
    :rotulo="rotulo"
    :no-computador="false"
    :titulo="tg('GE7.TITULO')"
    :texto="tg('GE7.TEXTO')"
    :email="email"
    motivo-da-ajuda="LOGIN"
    :pergunta-da-ajuda="$t('CONECTAR_EMAIL.GUIA.TRAVOU')"
  >
    <BotaoDeEntrar :rotulo="tg('GE7.ENTRAR')" />
    <button
      type="button"
      data-ja-escolhi
      class="self-start px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="ir('ge7r')"
    >
      {{ tg('GE7.JA_ESCOLHI') }}
    </button>
  </PassoDoGuia>

  <PassoDoGuia
    v-else-if="passo === 'ge7r'"
    :rotulo="rotulo"
    :titulo="tg('GE7.TITULO_R')"
    :texto="tg('GE7.TEXTO_R')"
    :email="email"
    motivo-da-ajuda="CHAVE"
  >
    <div class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        seta
        :rotulo="tg('GE7.CRIAR_DE_NOVO')"
        @click="ir('g1')"
      />
    </div>
  </PassoDoGuia>

  <PassoDoGuia v-else :rotulo="rotulo" :titulo="tg('G0.TITULO')" :email="email">
    <div class="flex flex-col sm:flex-row">
      <BotaoDaJornada
        seta
        :rotulo="$t('CONECTAR_EMAIL.GUIA.COMECAR')"
        @click="ir('g0')"
      />
    </div>
  </PassoDoGuia>
</template>
