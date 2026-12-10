<script setup>
// #3614 — um canal na grade. O cartão inteiro abre o canal: o link cobre o cartão por baixo (sem botão dentro dele), e o
// "⋯" e o botão de conserto ficam por cima, fora do link. Canal com problema ocupa a linha toda, com a borda na cor do
// problema e, embaixo de uma linha fina, o que aconteceu e o passo para resolver. Em conserto é nosso: âmbar, sem botão.
// Teclado do menu no padrão WAI-ARIA: Enter/Espaço/↓ abrem e focam o primeiro item, ↑/↓ andam, Esc fecha e volta o foco.
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { OnClickOutside } from '@vueuse/components';
import Button from 'dashboard/components-next/button/Button.vue';
import LogoDoCanal from './LogoDoCanal.vue';
import { haQuantoTempo } from './haQuantoTempo';
import {
  ESTADOS,
  SELOS,
  nomeEEndereco,
  plataformaDoLogin,
  tipoDoCanal,
} from './estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeApagar: { type: Boolean, default: false },
  // Reconectar o WhatsApp do celular: quem gerencia os canais (administrador ou inbox_manage).
  podeConectar: { type: Boolean, default: false },
  // Entrar de novo na conta do Instagram, Facebook, e-mail: quem gerencia integrações (integration_manage).
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
  // Quem não resolve nenhum aviso lê a quem pedir uma vez só, no topo da página: o cartão não repete.
  avisoNoCartao: { type: Boolean, default: true },
});

const emit = defineEmits(['apagar']);

const { t, locale } = useI18n();
const router = useRouter();

const id = computed(() => `canal-${props.caixa.id}`);
const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const selo = computed(() => SELOS[props.estado]);
const comProblema = computed(() => props.estado !== ESTADOS.FUNCIONANDO);
const emConserto = computed(() => props.estado === ESTADOS.EM_CONSERTO);

const chaveDaPlataforma = computed(() => plataformaDoLogin(props.caixa));
const plataforma = computed(() =>
  chaveDaPlataforma.value === 'CONTA'
    ? ''
    : t(`CANAIS_DE_ATENDIMENTO.PLATAFORMA.${chaveDaPlataforma.value}`)
);
const quando = computed(() =>
  haQuantoTempo(props.caixa.waha_desconectada_desde, {
    locale: locale?.value,
    agora: props.agora,
  })
);

// O que aconteceu, em uma frase: o nome já está no topo do cartão.
const frase = computed(() => {
  const params = { quando: quando.value, plataforma: plataforma.value };
  const com = (chave, semQuando) =>
    t(
      `CANAIS_DE_ATENDIMENTO.CARTAO.${quando.value ? chave : semQuando}`,
      params
    );
  switch (props.estado) {
    case ESTADOS.CAIU:
      return com('CAIU', 'CAIU_SEM_QUANDO');
    case ESTADOS.EM_CONSERTO:
      return com('EM_CONSERTO', 'EM_CONSERTO_SEM_QUANDO');
    case ESTADOS.NUNCA_CONECTOU:
      return t('CANAIS_DE_ATENDIMENTO.CARTAO.NUNCA_CONECTOU');
    case ESTADOS.BLOQUEADO:
      return t('CANAIS_DE_ATENDIMENTO.CARTAO.BLOQUEADO');
    case ESTADOS.PEDE_LOGIN:
      return plataforma.value
        ? t('CANAIS_DE_ATENDIMENTO.CARTAO.PEDE_LOGIN', params)
        : t('CANAIS_DE_ATENDIMENTO.CARTAO.PEDE_LOGIN_CONTA');
    default:
      return '';
  }
});

// A aba Conexão já mostra o QR (caiu, nunca conectou) e o que fazer com o número bloqueado; o pedido de login mostra o
// "Entrar de novo" no topo da tela do canal.
const ACOES = {
  [ESTADOS.CAIU]: { chave: 'CONECTAR_DE_NOVO', aba: 'connection' },
  [ESTADOS.NUNCA_CONECTOU]: { chave: 'CONECTAR', aba: 'connection' },
  [ESTADOS.BLOQUEADO]: { chave: 'VER_O_QUE_FAZER', aba: 'connection' },
  [ESTADOS.PEDE_LOGIN]: { chave: 'ENTRAR' },
};
const acao = computed(() => ACOES[props.estado] || null);
const temPermissao = computed(() =>
  props.estado === ESTADOS.PEDE_LOGIN ? props.podeEntrar : props.podeConectar
);
const rotuloDaAcao = computed(() => {
  if (acao.value.chave === 'ENTRAR' && !plataforma.value)
    return t('CANAIS_DE_ATENDIMENTO.CARTAO.ENTRAR_DE_NOVO');
  return t(`CANAIS_DE_ATENDIMENTO.CARTAO.${acao.value.chave}`, {
    plataforma: plataforma.value,
  });
});
const resolver = () =>
  router.push({
    name: 'settings_inbox_show',
    params: {
      inboxId: props.caixa.id,
      ...(acao.value.aba ? { tab: acao.value.aba } : {}),
    },
  });

const borda = computed(() => {
  if (!comProblema.value) return 'border-n-weak hover:border-n-strong';
  return emConserto.value
    ? 'border-n-amber-7 hover:border-n-amber-9'
    : 'border-n-ruby-7 hover:border-n-ruby-9';
});

const aberto = ref(false);
const botaoRef = ref(null);
const menuRef = ref(null);
const itens = () => [
  ...(menuRef.value?.querySelectorAll('[role="menuitem"]') || []),
];
const abrir = async () => {
  aberto.value = true;
  await nextTick();
  itens()[0]?.focus();
};
const fechar = ({ devolverFoco = true } = {}) => {
  if (!aberto.value) return;
  aberto.value = false;
  if (devolverFoco) botaoRef.value?.focus();
};
const alternar = () => (aberto.value ? fechar() : abrir());
const andar = passo => {
  const lista = itens();
  if (!lista.length) return;
  const atual = lista.indexOf(document.activeElement);
  lista[(atual + passo + lista.length) % lista.length].focus();
};
const apagar = () => {
  fechar({ devolverFoco: false });
  emit('apagar', props.caixa);
};
</script>

<template>
  <li
    class="relative flex flex-col transition-colors border rounded-2xl bg-n-solid-1 focus-within:border-n-brand"
    :class="[borda, comProblema ? 'md:col-span-2' : '']"
    :data-canal="caixa.id"
    :data-atencao="comProblema ? estado : undefined"
  >
    <router-link
      data-abrir
      :to="{ name: 'settings_inbox_show', params: { inboxId: caixa.id } }"
      :aria-labelledby="`${id}-nome ${id}-tipo ${id}-selo`"
      class="absolute inset-0 rounded-2xl focus-visible:outline-none"
    />

    <div
      class="flex gap-3 p-4 pointer-events-none"
      :class="comProblema ? 'items-center' : 'flex-col'"
    >
      <div class="flex items-center flex-1 min-w-0 gap-3">
        <LogoDoCanal :caixa="caixa" />
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <bdi
            :id="`${id}-nome`"
            dir="auto"
            class="text-base font-semibold truncate text-n-slate-12"
            :title="exibicao.nome"
            data-nome
          >
            {{ exibicao.nome }}
          </bdi>
          <span
            :id="`${id}-tipo`"
            class="flex flex-wrap items-center min-w-0 text-sm gap-x-1.5 text-n-slate-11"
          >
            <span class="shrink-0" data-tipo>{{ tipo }}</span>
            <template v-if="exibicao.endereco">
              <span
                class="rounded-full size-1 shrink-0 bg-n-slate-8"
                aria-hidden="true"
              />
              <bdi dir="auto" class="min-w-0 truncate" data-endereco>
                {{ exibicao.endereco }}
              </bdi>
            </template>
          </span>
        </div>
      </div>

      <div class="flex items-center gap-1" :class="comProblema ? '' : 'ps-14'">
        <span
          :id="`${id}-selo`"
          class="inline-flex items-center gap-1.5 px-2.5 py-1 text-xs font-medium rounded-full shrink-0"
          :class="selo.tom"
          :data-selo="estado"
        >
          <span
            class="rounded-full size-1.5"
            :class="selo.ponto"
            aria-hidden="true"
          />
          {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
        </span>
        <span class="flex-1" />
        <span
          class="i-ri-arrow-right-s-line size-5 shrink-0 text-n-slate-10 rtl:rotate-180"
          aria-hidden="true"
        />
        <OnClickOutside
          v-if="podeApagar"
          class="relative z-10 pointer-events-auto shrink-0"
          @trigger="fechar({ devolverFoco: false })"
        >
          <button
            ref="botaoRef"
            type="button"
            data-mais-opcoes
            aria-haspopup="menu"
            :aria-expanded="aberto"
            :aria-controls="`${id}-menu`"
            :aria-label="
              $t('CANAIS_DE_ATENDIMENTO.LINHA.MAIS_OPCOES', {
                nome: exibicao.nome,
              })
            "
            class="grid -me-2 rounded-xl size-11 place-items-center text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            @click="alternar"
            @keydown.down.prevent="abrir"
            @keydown.esc="fechar()"
          >
            <span class="i-ri-more-fill size-5" aria-hidden="true" />
          </button>
          <div
            v-if="aberto"
            :id="`${id}-menu`"
            ref="menuRef"
            role="menu"
            class="absolute z-30 p-1 mt-1 border shadow-lg end-0 top-full min-w-[12rem] rounded-xl border-n-weak bg-n-solid-1"
            @keydown.esc.prevent="fechar()"
            @keydown.down.prevent="andar(1)"
            @keydown.up.prevent="andar(-1)"
            @keydown.tab="fechar({ devolverFoco: false })"
          >
            <button
              type="button"
              role="menuitem"
              data-apagar
              class="flex items-center w-full gap-3 px-3 text-sm font-medium rounded-lg min-h-11 text-start text-n-ruby-11 hover:bg-n-ruby-2 focus-visible:bg-n-ruby-2 focus-visible:outline-none"
              @click="apagar"
            >
              <span class="i-ri-delete-bin-line size-4" aria-hidden="true" />
              {{ $t('CANAIS_DE_ATENDIMENTO.LINHA.APAGAR') }}
            </button>
          </div>
        </OnClickOutside>
      </div>
    </div>

    <div
      v-if="comProblema"
      class="flex flex-col gap-3 px-4 py-3 border-t pointer-events-none sm:flex-row sm:items-center"
      :class="emConserto ? 'border-n-amber-4' : 'border-n-ruby-4'"
    >
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <p class="mb-0 text-sm text-n-slate-12" data-frase>{{ frase }}</p>
        <p
          v-if="acao && !temPermissao && avisoNoCartao"
          data-sem-permissao
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CARTAO.SEM_PERMISSAO') }}
        </p>
      </div>
      <Button
        v-if="acao && temPermissao"
        data-resolver
        :label="rotuloDaAcao"
        :aria-label="
          $t('CANAIS_DE_ATENDIMENTO.CARTAO.ROTULO_DA_ACAO', {
            acao: rotuloDaAcao,
            nome: exibicao.nome,
          })
        "
        color="ruby"
        class="relative z-10 self-stretch pointer-events-auto min-h-11 sm:self-center sm:min-w-44 shrink-0"
        @click="resolver"
      />
    </div>
  </li>
</template>
