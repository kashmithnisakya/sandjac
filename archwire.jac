graph layers {
    """What starts, watches and removes a sandbox, one module per kind."""
    layer drivers {
        drivers.base | drivers.container | drivers.engine | drivers.fake | drivers.pick;
    }

    """The proxy that is a sandbox's only way out, a program of its own."""
    layer egress { egress.door | egress.main; }

    api | core.keep | core.spec | gate;
}

graph spaces {
    space sandjac: native {
        api
            | core.keep
            | core.spec
            | drivers.base
            | drivers.container
            | drivers.engine
            | drivers.fake
            | drivers.pick;
    }

    space egress: native { entry egress.main; egress.door; }

    space gate: native { entry gate; }

    app sandjac { run sandjac; }
    app egress { run egress; }
    app gate { run gate; }
}

graph import {
    edge Asked: core.spec --> drivers;
    edge Driven: drivers --> core.keep;

    include core.spec ++> drivers.fake | core.keep { Limits, SandboxFile }
    core.spec ++> drivers.base { Spec }
    core.spec ++> drivers.fake { Spec }
    core.spec ++> core.keep {
        Spec,
        spec_problem,
        spec_digest,
        NAME_RULE,
        LONGEST_SECONDS,
        is_name,
        copied,
    }
    core.spec ++> api { Spec }
    include core.spec ++> drivers.container { Limits }
    core.spec ++> drivers.container { Spec, SandboxFile, Reach }
    egress.door ++> egress.main { keep_door }
    drivers.engine ++> drivers.container { Reply, engine, engine_json }
    drivers.base ++> drivers.container { Driver, Features, Started, Seen }
    drivers.container ++> drivers.pick { Container }
    drivers.base ++> drivers.fake { Driver, Features, Started, Seen }
    drivers.base ++> drivers.pick { Driver }
    drivers.base ++> core.keep { Features, Seen }
    drivers.fake ++> drivers.pick { Fake }
    drivers.pick ++> core.keep { driver }
    core.keep ++> api { Answer, refused, create, read, listed, extend, stop, host_view }
}
